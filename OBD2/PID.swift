import Foundation

/// The readings the app asks for. All are OBD2 service 01 (live data), which is read-only:
/// nothing here touches airbag/SRS, ABS or service lights, or clears codes.
enum PID: UInt8, CaseIterable {
    case rpm = 0x0C
    case speed = 0x0D
    case coolant = 0x05
    case throttle = 0x11
    case load = 0x04

    static let supportedCommand = "0100"

    var command: String { String(format: "01%02X", rawValue) }

    var title: String {
        switch self {
        case .rpm: "Revs"
        case .speed: "Speed"
        case .coolant: "Coolant"
        case .throttle: "Throttle position"
        case .load: "Engine load"
        }
    }

    /// Decodes an ELM327 reply into rpm, km/h, °C or percent. Nil for "NO DATA", errors and garbage.
    func value(from reply: String) -> Double? {
        guard let bytes = Self.payloads(in: reply, pid: rawValue).first, let a = bytes.first.map(Double.init) else { return nil }
        switch self {
        case .rpm: return bytes.count >= 2 ? (a * 256 + Double(bytes[1])) / 4 : nil
        case .speed: return a
        case .coolant: return a - 40
        case .throttle, .load: return a * 100 / 255
        }
    }

    /// Decodes the reply to 0100: a 32-bit mask per ECU where the top bit is PID 01.
    static func supported(in reply: String) -> Set<PID> {
        let masks = payloads(in: reply, pid: 0).filter { $0.count >= 4 }
        return Set(allCases.filter { pid in
            let bit = Int(pid.rawValue) - 1
            return masks.contains { $0[bit / 8] & (0x80 >> (bit % 8)) != 0 }
        })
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
