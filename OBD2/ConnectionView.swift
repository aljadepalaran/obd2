import SwiftUI

struct ConnectionView: View {
    let scanner: OBDScanner
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error = scanner.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                switch scanner.phase {
                case .picking:
                    picker
                case .connecting(let step):
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(step)
                    }
                    Button("Cancel", role: .cancel, action: scanner.disconnect)
                case .live:
                    Label("Connected to \(scanner.deviceName)", systemImage: "checkmark.circle")
                    Button("Disconnect", role: .destructive, action: scanner.disconnect)
                }
            }
            .navigationTitle("Scanner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .refreshable { scanner.startScan() }
        }
        .onAppear(perform: scanner.startScan)
        .onDisappear(perform: scanner.stopScan)
    }

    @ViewBuilder
    private var picker: some View {
        switch scanner.bluetooth {
        case .poweredOn, .unknown, .resetting:
            devices("Likely OBD2 scanners", scanner.devices.filter(\.looksLikeOBD))
            devices("Other devices", scanner.devices.filter { !$0.looksLikeOBD && $0.name != nil })
            devices("Unnamed devices", scanner.devices.filter { !$0.looksLikeOBD && $0.name == nil })
            SwiftUI.Section {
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

    @ViewBuilder
    private func devices(_ title: String, _ devices: [Device]) -> some View {
        if !devices.isEmpty {
            SwiftUI.Section(title) {
                ForEach(devices) { device in
                    Button(device.displayName) { scanner.connect(to: device) }
                }
            }
        }
    }
}
