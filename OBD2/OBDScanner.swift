import CoreBluetooth
import Observation

struct Device: Identifiable {
    let peripheral: CBPeripheral
    let name: String?
    let looksLikeOBD: Bool
    var id: UUID { peripheral.identifier }
    var displayName: String { name ?? "Unnamed (\(id.uuidString.prefix(8)))" }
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
    private(set) var deviceName = ""
    /// Demo data covers every reading until a car is connected.
    private(set) var supported = Set(PID.allCases)
    private(set) var readings: [PID: Double] = [:]
    /// Only what is on screen is polled, which keeps the needles responsive.
    var visible: [PID] = [] {
        didSet { readings = readings.filter { visible.contains($0.key) } }
    }
    var errorMessage: String?

    // No Bluetooth standard exists for ELM327, but most adapters use one of these serial services.
    private static let usualServices = ["FFF0", "FFE0", "18F0", "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"].map { CBUUID(string: $0) }
    private static let usualNames = ["OBD", "ELM", "VLINK", "V-LINK", "VGATE", "VEEPEAK", "LELINK", "CARISTA", "KONNWEI"]

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var wantsScan = false
    @ObservationIgnored private var session: Task<Void, Never>?
    @ObservationIgnored private var pending: CheckedContinuation<String, Error>?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var notifier: CBCharacteristic?
    @ObservationIgnored private var writer: CBCharacteristic?

    override init() {
        super.init()
        Task {
            while true {
                if phase != .live {
                    let now = Date.timeIntervalSinceReferenceDate
                    for pid in visible { readings[pid] = pid.demoValue(at: now) }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func startScan() {
        wantsScan = true
        // Created on first use, so the Bluetooth permission prompt waits until it is needed.
        guard let central else {
            central = CBCentralManager(delegate: self, queue: .main)
            return
        }
        guard central.state == .poweredOn, phase == .picking else { return }
        devices = []
        central.stopScan()
        central.scanForPeripherals(withServices: nil)
    }

    func stopScan() {
        wantsScan = false
        errorMessage = nil
        if central?.state == .poweredOn { central?.stopScan() }
    }

    func connect(to device: Device) {
        guard phase == .picking, let central else { return }
        central.stopScan()
        errorMessage = nil
        deviceName = device.displayName
        phase = .connecting("Connecting…")
        session = Task {
            do {
                try await run(device.peripheral, central)
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
            central.cancelPeripheralConnection(device.peripheral)
            peripheral = nil
            readings = [:]
            supported = Set(PID.allCases)
            phase = .picking
            if wantsScan { startScan() }
        }
    }

    func disconnect() {
        session?.cancel()
        finish(.failure(CancellationError()))
    }

    // MARK: - Session

    private func run(_ peripheral: CBPeripheral, _ central: CBCentralManager) async throws {
        self.peripheral = peripheral
        peripheral.delegate = self
        try await request(timeout: 15) { central.connect(peripheral) }

        phase = .connecting("Looking for the scanner's data channel…")
        try await findSerialChannel(on: peripheral)

        phase = .connecting("Talking to the car…")
        // Echo, linefeeds, spaces and headers off, then auto-detect the car's protocol.
        for command in ["ATE0", "ATL0", "ATS0", "ATH0", "ATSP0"] { _ = try await send(command) }
        var ids: Set<UInt8> = []
        // Each mask's last bit says whether the next block of 32 exists.
        for base: UInt8 in [0x00, 0x20, 0x40, 0x60] where base == 0 || ids.contains(base) {
            let reply = try await send(String(format: "01%02X", base), timeout: base == 0 ? 30 : 10)
            ids.formUnion(PID.supportedIDs(in: reply, base: base))
        }
        guard !ids.isEmpty else { throw OBDError.noCar }

        supported = Set(PID.allCases.filter { ids.contains($0.rawValue) })
        readings = [:]
        phase = .live
        var turn = 0
        while true {
            let wanted = visible.filter(supported.contains)
            let slow = wanted.filter { !$0.isFast }
            let batch = wanted.filter(\.isFast) + (slow.isEmpty ? [] : [slow[turn % slow.count]])
            turn += 1
            if batch.isEmpty { try await Task.sleep(for: .milliseconds(250)) }
            for pid in batch {
                let value = pid.value(from: try await send(pid.command))
                // The user may have changed page while waiting.
                if visible.contains(pid) { readings[pid] = value }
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
            if wantsScan { startScan() }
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
