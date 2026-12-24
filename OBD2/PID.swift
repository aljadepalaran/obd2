import Foundation

enum Section: CaseIterable {
    case dashboard, engine, air, fuel, throttle, temperature, emissions, vehicle

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .engine: "Engine"
        case .air: "Air intake"
        case .fuel: "Fuel"
        case .throttle: "Throttle"
        case .temperature: "Temperatures"
        case .emissions: "Oxygen & emissions"
        case .vehicle: "Vehicle"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .engine: "engine.combustion"
        case .air: "wind"
        case .fuel: "fuelpump"
        case .throttle: "pedal.accelerator"
        case .temperature: "thermometer.medium"
        case .emissions: "aqi.medium"
        case .vehicle: "car"
        }
    }

    var pids: [PID] {
        switch self {
        case .dashboard: [.rpm, .speed, .coolant, .throttle, .load, .maf, .fuelRate, .intakeTemp, .fuelLevel, .voltage]
        case .engine: [.rpm, .load, .absoluteLoad, .timing, .demandTorque, .actualTorque, .referenceTorque]
        case .air: [.maf, .manifoldPressure, .barometric, .intakeTemp]
        case .fuel: [.fuelRate, .fuelLevel, .shortTrim, .longTrim, .railPressure, .ethanol]
        case .throttle: [.throttle, .relativeThrottle, .throttleB, .throttleCommand, .pedalD, .pedalE]
        case .temperature: [.coolant, .oilTemp, .intakeTemp, .ambientTemp, .catalystTemp]
        case .emissions: [.lambda, .lambdaCommand, .oxygenVoltage, .egr, .evapPurge]
        case .vehicle: [.speed, .voltage, .runTime, .distanceSinceClear]
        }
    }
}

/// The readings the app asks for. All are OBD2 service 01 (live data), which is read-only:
/// nothing here touches airbag/SRS, ABS or service lights, or clears codes.
enum PID: UInt8, CaseIterable {
    case load = 0x04, coolant = 0x05, shortTrim = 0x06, longTrim = 0x07, manifoldPressure = 0x0B, rpm = 0x0C, speed = 0x0D
    case timing = 0x0E, intakeTemp = 0x0F, maf = 0x10, throttle = 0x11, oxygenVoltage = 0x15, runTime = 0x1F
    case railPressure = 0x23, egr = 0x2C, evapPurge = 0x2E, fuelLevel = 0x2F, distanceSinceClear = 0x31, barometric = 0x33
    case lambda = 0x34, catalystTemp = 0x3C
    case voltage = 0x42, absoluteLoad = 0x43, lambdaCommand = 0x44, relativeThrottle = 0x45, ambientTemp = 0x46, throttleB = 0x47
    case pedalD = 0x49, pedalE = 0x4A, throttleCommand = 0x4C, ethanol = 0x52, oilTemp = 0x5C, fuelRate = 0x5E
    case demandTorque = 0x61, actualTorque = 0x62, referenceTorque = 0x63

    enum Unit { case rpm, kmh, celsius, percent, signedPercent, gramsPerSecond, kPa, litresPerHour, volts, lambda, degrees, newtonMetres, seconds, km }

    /// value = raw * scale + offset, where raw is the first one or two bytes. `range` is the span the gauges draw.
    struct Spec {
        let title: String
        let bytes: Int
        let scale: Double
        let offset: Double
        let unit: Unit
        let range: ClosedRange<Double>
    }

    var spec: Spec {
        func s(_ title: String, _ bytes: Int, _ scale: Double, _ offset: Double, _ unit: Unit, _ range: ClosedRange<Double>) -> Spec {
            Spec(title: title, bytes: bytes, scale: scale, offset: offset, unit: unit, range: range)
        }
        let percent = 100.0 / 255
        return switch self {
        case .load: s("Engine load", 1, percent, 0, .percent, 0...100)
        case .coolant: s("Coolant", 1, 1, -40, .celsius, 40...130)
        case .shortTrim: s("Short-term fuel trim", 1, 100.0 / 128, -100, .signedPercent, -25...25)
        case .longTrim: s("Long-term fuel trim", 1, 100.0 / 128, -100, .signedPercent, -25...25)
        case .manifoldPressure: s("Manifold pressure", 1, 1, 0, .kPa, 0...120)
        case .rpm: s("Revs", 2, 0.25, 0, .rpm, 0...8000)
        case .speed: s("Speed", 1, 1, 0, .kmh, 0...220)
        case .timing: s("Ignition advance", 1, 0.5, -64, .degrees, -20...60)
        case .intakeTemp: s("Intake air", 1, 1, -40, .celsius, -20...80)
        case .maf: s("Mass air flow", 2, 0.01, 0, .gramsPerSecond, 0...150)
        case .throttle: s("Throttle", 1, percent, 0, .percent, 0...100)
        case .oxygenVoltage: s("Rear O₂ sensor", 1, 0.005, 0, .volts, 0...1.275)
        case .runTime: s("Time since start", 2, 1, 0, .seconds, 0...7200)
        case .railPressure: s("Fuel rail pressure", 2, 10, 0, .kPa, 0...25000)
        case .egr: s("Commanded EGR", 1, percent, 0, .percent, 0...100)
        case .evapPurge: s("EVAP purge", 1, percent, 0, .percent, 0...100)
        case .fuelLevel: s("Fuel level", 1, percent, 0, .percent, 0...100)
        case .distanceSinceClear: s("Distance since codes cleared", 2, 1, 0, .km, 0...65535)
        case .barometric: s("Barometric pressure", 1, 1, 0, .kPa, 60...110)
        case .lambda: s("Front O₂ sensor", 2, 2.0 / 65536, 0, .lambda, 0.5...1.5)
        case .catalystTemp: s("Catalytic converter", 2, 0.1, -40, .celsius, 0...1000)
        case .voltage: s("Battery voltage", 2, 0.001, 0, .volts, 10...16)
        case .absoluteLoad: s("Absolute load", 2, percent, 0, .percent, 0...100)
        case .lambdaCommand: s("Commanded air-fuel ratio", 2, 2.0 / 65536, 0, .lambda, 0.5...1.5)
        case .relativeThrottle: s("Relative throttle", 1, percent, 0, .percent, 0...100)
        case .ambientTemp: s("Outside air", 1, 1, -40, .celsius, -20...50)
        case .throttleB: s("Throttle sensor B", 1, percent, 0, .percent, 0...100)
        case .pedalD: s("Pedal sensor D", 1, percent, 0, .percent, 0...100)
        case .pedalE: s("Pedal sensor E", 1, percent, 0, .percent, 0...100)
        case .throttleCommand: s("Commanded throttle", 1, percent, 0, .percent, 0...100)
        case .ethanol: s("Ethanol in fuel", 1, percent, 0, .percent, 0...100)
        case .oilTemp: s("Engine oil", 1, 1, -40, .celsius, 40...150)
        case .fuelRate: s("Fuel rate", 2, 0.05, 0, .litresPerHour, 0...40)
        case .demandTorque: s("Requested torque", 1, 1, -125, .percent, -25...100)
        case .actualTorque: s("Actual torque", 1, 1, -125, .percent, -25...100)
        case .referenceTorque: s("Reference torque", 2, 1, 0, .newtonMetres, 0...400)
        }
    }

    var command: String { String(format: "01%02X", rawValue) }

    /// Quickly changing readings, polled on every cycle; the rest take turns.
    var isFast: Bool { [.rpm, .speed, .throttle].contains(self) }

    // Mazda 3 (2014) 2.0 petrol. The coolant band is a general guide, not a Mazda specification.
    static let redline = 6500.0
    static let normalCoolant = 80.0...105.0

    /// Decodes an ELM327 reply into the spec's unit. Nil for "NO DATA", errors and garbage.
    func value(from reply: String) -> Double? {
        let spec = spec
        guard let bytes = Self.payloads(in: reply, pid: rawValue).first, bytes.count >= spec.bytes else { return nil }
        let raw = bytes.prefix(spec.bytes).reduce(0.0) { $0 * 256 + Double($1) }
        return raw * spec.scale + spec.offset
    }

    /// Decodes the reply to 0100, 0120, 0140...: a 32-bit mask per ECU where the top bit is PID base + 1.
    static func supportedIDs(in reply: String, base: UInt8) -> Set<UInt8> {
        let masks = payloads(in: reply, pid: base).filter { $0.count >= 4 }
        return Set((0..<32).filter { bit in
            masks.contains { $0[bit / 8] & (0x80 >> (bit % 8)) != 0 }
        }.map { base + UInt8($0) + 1 })
    }

    /// Demo value: sweeps the whole gauge so every state of the UI can be seen.
    func demoValue(at time: Double) -> Double {
        let range = spec.range, period = 14 + Double(rawValue % 9)
        return range.lowerBound + (range.upperBound - range.lowerBound) * (0.5 - 0.5 * cos(time * 2 * .pi / period))
    }

    static let usesMiles = Locale.current.measurementSystem != .metric

    /// Number and unit to show, in the region's units.
    func display(_ value: Double) -> (number: String, unit: String) {
        func number(_ v: Double, _ decimals: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(decimals))) }
        return switch spec.unit {
        case .rpm: (number(value), "rpm")
        case .kmh: Self.usesMiles ? (number(value / 1.609344), "mph") : (number(value), "km/h")
        case .km: Self.usesMiles ? (number(value / 1.609344), "mi") : (number(value), "km")
        case .celsius: (Measurement(value: value, unit: UnitTemperature.celsius).formatted(
            .measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0)))), "")
        case .percent: (number(value), "%")
        case .signedPercent: (value.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))), "%")
        case .gramsPerSecond: (number(value, 1), "g/s")
        case .kPa: (number(value), "kPa")
        case .litresPerHour: (number(value, 1), "L/h")
        case .volts: (number(value, 2), "V")
        case .lambda: (number(value, 2), "λ")
        case .degrees: (number(value), "°")
        case .newtonMetres: (number(value), "Nm")
        case .seconds: (Duration.seconds(value).formatted(.time(pattern: .hourMinuteSecond)), "")
        }
    }

    /// Data bytes of each "41 <pid> ..." line; several ECUs may each answer with a line.
    private static func payloads(in reply: String, pid: UInt8) -> [[UInt8]] {
        let header = String(format: "41%02X", pid)
        return reply.uppercased()
            .replacingOccurrences(of: "SEARCHING...", with: "")
            .split(whereSeparator: \.isNewline)
            .map { $0.filter { !$0.isWhitespace } }
            .filter { $0.hasPrefix(header) }
            .compactMap { line in
                let hex = Array(line.dropFirst(header.count))
                let bytes = stride(from: 0, to: hex.count - 1, by: 2).compactMap { UInt8(String(hex[$0...$0 + 1]), radix: 16) }
                return bytes.count * 2 == hex.count ? bytes : nil
            }
    }
}
