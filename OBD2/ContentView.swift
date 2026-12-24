import SwiftUI

struct ContentView: View {
    @Bindable var scanner: OBDScanner

    var body: some View {
        NavigationStack {
            switch scanner.phase {
            case .picking:
                DevicePicker(scanner: scanner)
            case .connecting(let step):
                VStack(spacing: 24) {
                    ProgressView(step)
                    Button("Cancel", action: scanner.disconnect)
                }
            case .live:
                Dashboard(supported: scanner.supported, readings: scanner.readings)
                    .toolbar { Button("Disconnect", action: scanner.disconnect) }
            }
        }
        .onChange(of: scanner.phase) { _, phase in
            // Keep the screen on while it is being used as a dashboard.
            UIApplication.shared.isIdleTimerDisabled = phase == .live
        }
        .alert("Couldn't read the scanner", isPresented: Binding(
            get: { scanner.errorMessage != nil },
            set: { if !$0 { scanner.errorMessage = nil } }
        )) {} message: {
            Text(scanner.errorMessage ?? "")
        }
    }
}

struct DevicePicker: View {
    let scanner: OBDScanner

    var body: some View {
        List {
            switch scanner.bluetooth {
            case .poweredOn, .unknown, .resetting:
                section("Likely OBD2 scanners", scanner.devices.filter(\.looksLikeOBD))
                section("Other devices", scanner.devices.filter { !$0.looksLikeOBD && $0.name != nil })
                section("Unnamed devices", scanner.devices.filter { !$0.looksLikeOBD && $0.name == nil })
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Searching…")
                    }
                } footer: {
                    Text("Plug the scanner in and turn the ignition on. If it never appears, close other OBD apps. It may also be a Bluetooth Classic model, which iOS doesn't let apps use: you need one sold as Bluetooth LE or iPhone compatible.")
                }
            case .unauthorized:
                Text("Allow Bluetooth for this app in Settings > Privacy & Security > Bluetooth.")
            case .poweredOff:
                Text("Turn on Bluetooth to find your scanner.")
            default:
                Text("This device doesn't support Bluetooth LE.")
            }
        }
        .navigationTitle("Choose your scanner")
        .refreshable { scanner.scan() }
    }

    @ViewBuilder
    private func section(_ title: String, _ devices: [Device]) -> some View {
        if !devices.isEmpty {
            Section(title) {
                ForEach(devices) { device in
                    Button(device.name ?? "Unnamed (\(device.id.uuidString.prefix(8)))") { scanner.connect(to: device) }
                }
            }
        }
    }
}

struct Dashboard: View {
    let supported: Set<PID>
    let readings: [PID: Double]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                ForEach(PID.allCases, id: \.self) { pid in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pid.title)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text(text(for: pid))
                            .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 20))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding()
        }
        .navigationTitle("Live data")
    }

    private func text(for pid: PID) -> String {
        guard supported.contains(pid) else { return "Not supported" }
        guard let value = readings[pid] else { return "–" }
        let whole = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
        // Speed and temperature follow the region's units (mph or km/h, °F or °C).
        return switch pid {
        case .rpm: value.formatted(whole) + " rpm"
        case .speed: Measurement(value: value, unit: UnitSpeed.kilometersPerHour)
            .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: whole))
        case .coolant: Measurement(value: value, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: whole))
        case .throttle, .load: value.formatted(whole) + "%"
        }
    }
}

#Preview {
    NavigationStack {
        Dashboard(supported: [.rpm, .speed, .coolant, .throttle],
                  readings: [.rpm: 2150, .speed: 64, .coolant: 90, .throttle: 23])
    }
}
