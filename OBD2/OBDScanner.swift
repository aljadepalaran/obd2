import CoreBluetooth
import Observation

struct Device: Identifiable {
    let peripheral: CBPeripheral
    let name: String?
    let looksLikeOBD: Bool
    var id: UUID { peripheral.identifier }
}

enum OBDError: LocalizedError {
    case timeout, disconnected, notAnAdapter, noCar

    var errorDescription: String? {
        switch self {
        case .timeout: "The device stopped responding."
        case .disconnected: "The Bluetooth connection was lost."
        case .notAnAdapter: "That device doesn't respond like an ELM327 scanner. Try another one."
        case .noCar: "The scanner works, but the car isn't answering. Check that it's plugged in fully and the ignition is on."
        }
    }
}

@Observable
final class OBDScanner: NSObject {
    enum Phase: Equatable {
        case picking
        case connecting(String)
        case live
    }

    private(set) var phase = Phase.picking
    private(set) var bluetooth = CBManagerState.unknown
    private(set) var devices: [Device] = []
    private(set) var supported: Set<PID> = []
    private(set) var readings: [PID: Double] = [:]
    var errorMessage: String?

    // No Bluetooth standard exists for ELM327, but most adapters use one of these serial services.
    private static let usualServices = ["FFF0", "FFE0", "18F0", "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"].map { CBUUID(string: $0) }
    private static let usualNames = ["OBD", "ELM", "VLINK", "V-LINK", "VGATE", "VEEPEAK", "LELINK", "CARISTA", "KONNWEI"]

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var session: Task<Void, Never>?
    @ObservationIgnored private var pending: CheckedContinuation<String, Error>?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var notifier: CBCharacteristic?
    @ObservationIgnored private var writer: CBCharacteristic?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func scan() {
        guard central.state == .poweredOn else { return }
        devices = []
        central.stopScan()
        central.scanForPeripherals(withServices: nil)
    }

    func connect(to device: Device) {
        guard phase == .picking else { return }
        central.stopScan()
        phase = .connecting("Connecting…")
        session = Task {
            do {
                try await run(device.peripheral)
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
            central.cancelPeripheralConnection(device.peripheral)
            peripheral = nil
            readings = [:]
            phase = .picking
            scan()
        }
    }

    func disconnect() {
        session?.cancel()
        finish(.failure(CancellationError()))
    }

    // MARK: - Session

    private func run(_ peripheral: CBPeripheral) async throws {
        self.peripheral = peripheral
        peripheral.delegate = self
        try await request(timeout: 15) { central.connect(peripheral) }

        phase = .connecting("Looking for the scanner's data channel…")
        try await findSerialChannel(on: peripheral)

        phase = .connecting("Talking to the car…")
        // Echo, linefeeds, spaces and headers off, then auto-detect the car's protocol.
        for command in ["ATE0", "ATL0", "ATS0", "ATH0", "ATSP0"] { _ = try await send(command) }
        supported = PID.supported(in: try await send(PID.supportedCommand, timeout: 30))
        guard !supported.isEmpty else { throw OBDError.noCar }

        phase = .live
        while true {
            for pid in PID.allCases where supported.contains(pid) {
                readings[pid] = pid.value(from: try await send(pid.command))
            }
        }
    }

    /// Tries every notify/write pair until one answers a reset with the ELM327 ">" prompt.
    private func findSerialChannel(on peripheral: CBPeripheral) async throws {
        try await request(timeout: 10) { peripheral.discoverServices(nil) }
        let services = (peripheral.services ?? []).sorted {
            Self.usualServices.contains($0.uuid) && !Self.usualServices.contains($1.uuid)
        }
        for service in services {
            try await request(timeout: 10) { peripheral.discoverCharacteristics(nil, for: service) }
            let all = service.characteristics ?? []
            let writers = all.filter { !$0.properties.isDisjoint(with: [.write, .writeWithoutResponse]) }
            for notifier in all where !notifier.properties.isDisjoint(with: [.notify, .indicate]) {
                // A dedicated write characteristic is the likelier one, so the shared one goes last.
                for writer in writers.filter({ $0 != notifier }) + writers.filter({ $0 == notifier }) {
                    self.notifier = notifier
                    self.writer = writer
                    do {
                        if !notifier.isNotifying {
                            // Long timeout: iOS may be showing a pairing PIN prompt here.
                            try await request(timeout: 30) { peripheral.setNotifyValue(true, for: notifier) }
                        }
                        _ = try await send("ATZ", timeout: 3)
                        // Let any second prompt from an interrupted command arrive, so replies stay in step.
                        try await Task.sleep(for: .seconds(1))
                        return
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        guard peripheral.state == .connected else { throw OBDError.disconnected }
                    }
                }
            }
        }
        throw OBDError.notAnAdapter
    }

    private func send(_ command: String, timeout: Double = 10) async throws -> String {
        guard let peripheral, let writer, peripheral.state == .connected else { throw OBDError.disconnected }
        return try await request(timeout: timeout) {
            peripheral.writeValue(Data((command + "\r").utf8), for: writer,
                                  type: writer.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse)
        }
    }

    /// Starts one Bluetooth operation and waits for its delegate callback. Only one runs at a time.
    @discardableResult
    private func request(timeout: Double, _ start: () -> Void) async throws -> String {
        try Task.checkCancellation()
        buffer = ""
        let timer = Task {
            try await Task.sleep(for: .seconds(timeout))
            if !Task.isCancelled { finish(.failure(OBDError.timeout)) }
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation {
            pending = $0
            start()
        }
    }

    private func finish(_ result: Result<String, Error>) {
        pending?.resume(with: result)
        pending = nil
    }

    private func finish(_ error: Error?) {
        finish(error.map { .failure($0) } ?? .success(""))
    }
}

extension OBDScanner: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetooth = central.state
        if central.state == .poweredOn {
            if phase == .picking { scan() }
        } else {
            devices = []
            finish(.failure(OBDError.disconnected))
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let device = Device(
            peripheral: peripheral,
            name: name,
            looksLikeOBD: Self.usualNames.contains { name?.uppercased().contains($0) == true }
                || services.contains { Self.usualServices.contains($0) }
        )
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else {
            devices.append(device)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        finish(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finish(error ?? OBDError.disconnected)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if peripheral == self.peripheral { finish(OBDError.disconnected) }
    }
}

extension OBDScanner: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        finish(error)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        finish(error)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic == notifier { finish(error) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == notifier, let data = characteristic.value else { return }
        // ELM327 replies arrive in chunks and end with a ">" prompt. Clones may pad with NULs.
        buffer += String(decoding: data.filter { $0 != 0 }, as: UTF8.self)
        if buffer.contains(">") { finish(.success(buffer.replacingOccurrences(of: ">", with: ""))) }
    }
}
