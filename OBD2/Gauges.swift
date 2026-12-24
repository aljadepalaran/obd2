import SwiftUI

/// One reading as the gauges need it. `value` is nil when the car hasn't answered.
struct Reading {
    let pid: PID
    let value: Double?
    let supported: Bool

    var number: String { supported ? value.map { pid.display($0).number } ?? "–" : "–" }
    var unit: String { supported ? value.map { pid.display($0).unit } ?? "" : "Not supported" }
    var fraction: Double { value.map(fraction(of:)) ?? 0 }

    func fraction(of value: Double) -> Double {
        let range = pid.spec.range
        return min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }

    /// The marked part of the scale: redline for revs, normal operating band for coolant.
    var zone: (from: Double, to: Double, color: Color)? {
        switch pid {
        case .rpm: (fraction(of: PID.redline), 1, .red)
        case .coolant: (fraction(of: PID.normalCoolant.lowerBound), fraction(of: PID.normalCoolant.upperBound), .green)
        default: nil
        }
    }

    /// Says in words what the zone colour shows.
    var note: String? {
        switch pid {
        case .rpm:
            return "Redline \(pid.display(PID.redline).number)"
        case .coolant:
            let band = "\(pid.display(PID.normalCoolant.lowerBound).number)–\(pid.display(PID.normalCoolant.upperBound).number)"
            guard let value else { return "Normal \(band)" }
            if value < PID.normalCoolant.lowerBound { return "Warming up · normal \(band)" }
            return value > PID.normalCoolant.upperBound ? "Too hot · normal \(band)" : "Normal \(band)"
        default:
            return nil
        }
    }

    /// Scale labels as (position, text), for the dials that have them.
    var ticks: [(at: Double, label: String)] {
        switch pid {
        case .rpm: (0...8).map { (Double($0) / 8, "\($0)") }
        case .speed: stride(from: 0, through: PID.usesMiles ? 120 : 220, by: 20).map {
            (fraction(of: Double($0) * (PID.usesMiles ? 1.609344 : 1)), "\($0)")
        }
        default: []
        }
    }
}

nonisolated private struct Arc: Shape {
    var from: Double
    var to: Double
    let radius: Double  // as a fraction of the dial's width

    var animatableData: Double {
        get { to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path {
            $0.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width * radius,
                      startAngle: .degrees(150 + 240 * from), endAngle: .degrees(150 + 240 * to), clockwise: false)
        }
    }
}

struct Dial: View {
    let reading: Reading
    var hand = true

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            // Dials without a hand are drawn small, so their labels are proportionally larger.
            let label = size * (hand ? 0.065 : 0.1)
            ZStack {
                Arc(from: 0, to: 1, radius: 0.43).stroke(.fill.secondary, lineWidth: size * 0.05)
                Arc(from: 0, to: reading.fraction, radius: 0.43).stroke(.teal, lineWidth: size * 0.05)
                    .animation(.linear(duration: 0.25), value: reading.fraction)
                if let zone = reading.zone {
                    Arc(from: zone.from, to: zone.to, radius: 0.475).stroke(zone.color, lineWidth: size * 0.018)
                }
                ForEach(reading.ticks, id: \.label) { tick in
                    let angle = Angle.degrees(150 + 240 * tick.at).radians
                    Text(tick.label)
                        .font(.system(size: size * 0.05, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .offset(x: cos(angle) * size * 0.355, y: sin(angle) * size * 0.355)
                }
                if hand {
                    // Starts clear of the centre so it never covers the number.
                    Capsule()
                        .fill(.primary)
                        .frame(width: size * 0.17, height: size * 0.018)
                        .offset(x: size * 0.375)
                        .rotationEffect(.degrees(150 + 240 * reading.fraction))
                        .animation(.linear(duration: 0.25), value: reading.fraction)
                }
                VStack(spacing: 0) {
                    Text(reading.number)
                        .font(.system(size: size * (hand ? 0.17 : 0.21), weight: .semibold, design: .rounded).monospacedDigit())
                    Text(reading.unit)
                        .font(.system(size: label, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: size * (hand ? 0.54 : 0.7))
                Text(reading.pid.spec.title)
                    .font(.system(size: label, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: size * (hand ? 0.6 : 0.9))
                    .offset(y: size * (hand ? 0.33 : 0.36))
            }
            .frame(width: size, height: size)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.pid.spec.title)
        .accessibilityValue("\(reading.number) \(reading.unit)")
    }
}

struct Bar: View {
    let reading: Reading

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(reading.pid.spec.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(reading.number).font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                Text(reading.unit).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            GeometryReader { geometry in
                let width = geometry.size.width
                Capsule().fill(.fill.secondary).frame(height: 12)
                Capsule().fill(.teal).frame(width: width * reading.fraction, height: 12)
                    .animation(.linear(duration: 0.25), value: reading.fraction)
                if let zone = reading.zone {
                    Capsule().fill(zone.color)
                        .frame(width: width * (zone.to - zone.from), height: 4)
                        .offset(x: width * zone.from, y: 15)
                }
            }
            .frame(height: 19)
            if let note = reading.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}
