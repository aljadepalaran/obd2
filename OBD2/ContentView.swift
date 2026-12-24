import SwiftUI

struct ContentView: View {
    @Bindable var scanner: OBDScanner
    @State private var section = Section.dashboard
    @State private var minimised = false
    @State private var showConnection = false

    private static let minimisedPIDs: [PID] = [.speed, .rpm, .fuelRate, .maf, .coolant, .throttle]

    var body: some View {
        Group {
            if minimised {
                VStack(spacing: 8) {
                    HStack {
                        connectionButton
                        Spacer()
                        viewButton("Exit minimised view", "arrow.up.left.and.arrow.down.right")
                    }
                    MinimisedView(reading: reading)
                }
                .padding()
            } else {
                HStack(spacing: 0) {
                    navigation
                    Divider().ignoresSafeArea()
                    VStack(spacing: 0) {
                        HStack {
                            Text(section.title).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                            Spacer()
                            connectionButton
                            viewButton("Minimised view", "arrow.down.right.and.arrow.up.left")
                        }
                        .padding()
                        SectionPage(section: section, reading: reading).id(section)
                    }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .statusBarHidden(minimised)
        .onChange(of: minimised ? Self.minimisedPIDs : section.pids, initial: true) { _, pids in
            scanner.visible = pids
        }
        .onChange(of: scanner.phase) { _, phase in
            // Keep the screen on while it is being used as a dashboard.
            UIApplication.shared.isIdleTimerDisabled = phase == .live
            if phase == .live { showConnection = false }
        }
        .sheet(isPresented: $showConnection) { ConnectionView(scanner: scanner) }
        // While the sheet is open it shows the error itself.
        .alert("Scanner disconnected", isPresented: Binding(
            get: { scanner.errorMessage != nil && !showConnection },
            set: { if !$0 { scanner.errorMessage = nil } }
        )) {} message: {
            Text((scanner.errorMessage ?? "") + " The gauges are now showing demo data.")
        }
    }

    private func reading(_ pid: PID) -> Reading {
        Reading(pid: pid, value: scanner.readings[pid], supported: scanner.supported.contains(pid))
    }

    private var navigation: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Section.allCases, id: \.self) { item in
                    Button { section = item } label: {
                        Image(systemName: item.icon)
                            .font(.title3)
                            .frame(width: 48, height: 48)
                            .foregroundStyle(item == section ? Color.white : .secondary)
                            .background(item == section ? Color.teal : .clear, in: .rect(cornerRadius: 12))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(item == section ? .isSelected : [])
                }
            }
            .padding(8)
        }
        .scrollIndicators(.hidden)
        .frame(width: 64)
    }

    private var connectionButton: some View {
        Button { showConnection = true } label: {
            switch scanner.phase {
            case .picking: Label("Demo · Connect", systemImage: "antenna.radiowaves.left.and.right.slash")
            case .connecting: Label("Demo · Connecting", systemImage: "antenna.radiowaves.left.and.right")
            case .live: Label("Live", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
        .font(.subheadline.weight(.semibold))
        .fixedSize()
        .buttonStyle(.bordered)
        .tint(scanner.phase == .live ? .green : .orange)
        .accessibilityHint("Manages the scanner connection")
    }

    private func viewButton(_ label: String, _ icon: String) -> some View {
        Button { minimised.toggle() } label: { Image(systemName: icon).frame(minHeight: 22) }
            .buttonStyle(.bordered)
            .accessibilityLabel(label)
    }
}

private struct SectionPage: View {
    let section: Section
    let reading: (PID) -> Reading

    private static let dials: [PID] = [.rpm, .speed, .coolant]

    var body: some View {
        let dials = section.pids.filter(Self.dials.contains)
        ScrollView {
            VStack(spacing: 16) {
                if !dials.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 420), spacing: 16)], spacing: 16) {
                        ForEach(dials, id: \.self) { pid in
                            VStack(spacing: 0) {
                                Dial(reading: reading(pid))
                                Text(reading(pid).note ?? " ").font(.caption).foregroundStyle(.secondary)
                            }
                            .card()
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                    ForEach(section.pids.filter { !Self.dials.contains($0) }, id: \.self) { pid in
                        Bar(reading: reading(pid)).card()
                    }
                }
            }
            .padding([.horizontal, .bottom])
        }
    }
}

private struct MinimisedView: View {
    let reading: (PID) -> Reading

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 600
            let readouts = Group {
                Dial(reading: reading(.fuelRate), hand: false)
                Dial(reading: reading(.maf), hand: false)
            }
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                HStack(spacing: 16) {
                    Dial(reading: reading(.speed))
                    if wide {
                        VStack(spacing: 16) { readouts }.frame(width: geometry.size.width * 0.22)
                    }
                    Dial(reading: reading(.rpm))
                }
                // A narrow portrait phone has no room between the dials.
                if !wide { HStack(spacing: 16) { readouts }.frame(maxWidth: 280) }
                Spacer(minLength: 0)
                let bars = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(spacing: 16))
                bars {
                    Bar(reading: reading(.coolant))
                    Bar(reading: reading(.throttle))
                }
            }
        }
    }
}
