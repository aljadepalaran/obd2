import Testing
@testable import OBD2

struct PIDTests {
    @Test func decodesReadings() {
        #expect(PID.rpm.command == "010C")
        #expect(PID.rpm.value(from: "410C1AF8\r\r") == 1726)
        #expect(PID.speed.value(from: "41 0D 40 \r") == 64)
        #expect(PID.coolant.value(from: "0105\r41057B\r") == 83)  // echo still on
        #expect(PID.coolant.value(from: "410500\r") == -40)
        #expect(PID.throttle.value(from: "4111FF\r") == 100)
        #expect(PID.load.value(from: "410400\r410480\r") == 0)  // two ECUs: first wins
    }

    @Test(arguments: ["", "NO DATA\r", "?\r", "UNABLE TO CONNECT\r", "410D40\r", "410C\r", "410C1\r", "410C1A\r", "410CZZZZ\r"])
    func rejectsBadReplies(reply: String) {
        #expect(PID.rpm.value(from: reply) == nil)
    }

    @Test func readsSupportedMask() {
        #expect(PID.supported(in: "SEARCHING...\r4100BE3EB813\r") == Set(PID.allCases))
        #expect(PID.supported(in: "SEARCHING...410000180000\r") == [.rpm, .speed])
        #expect(PID.supported(in: "410000100000\r410008000000\r") == [.rpm, .coolant])
        #expect(PID.supported(in: "UNABLE TO CONNECT\r").isEmpty)
    }
}
