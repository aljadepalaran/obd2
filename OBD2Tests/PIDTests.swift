import Testing
import UIKit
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

    @Test func decodesWiderReadings() {
        #expect(PID.maf.value(from: "41100190\r") == 4)
        #expect(PID.fuelRate.value(from: "415E0028\r") == 2)
        #expect(PID.shortTrim.value(from: "410680\r") == 0)
        #expect(PID.lambda.value(from: "413480007FFF\r") == 1)  // trailing sensor current is ignored
        #expect(PID.catalystTemp.value(from: "413C1130\r") == 400)
        #expect(PID.actualTorque.value(from: "416287\r") == 10)
    }

    @Test func readsSupportedMask() {
        #expect(PID.supportedIDs(in: "SEARCHING...\r410000180000\r", base: 0) == [0x0C, 0x0D])
        #expect(PID.supportedIDs(in: "SEARCHING...410000100001\r", base: 0) == [0x0C, 0x20])
        #expect(PID.supportedIDs(in: "410000100000\r410008000000\r", base: 0) == [0x0C, 0x05])
        #expect(PID.supportedIDs(in: "414000000005\r", base: 0x40) == [0x5E, 0x60])
        #expect(PID.supportedIDs(in: "UNABLE TO CONNECT\r", base: 0).isEmpty)
    }

    @Test func everyReadingHasAPage() {
        #expect(Set(Section.allCases.flatMap(\.pids)) == Set(PID.allCases))
    }

    @Test func demoStaysOnTheGauge() {
        for pid in PID.allCases {
            for time in 0..<60 { #expect(pid.spec.range.contains(pid.demoValue(at: Double(time)))) }
        }
    }

    @Test(arguments: Section.allCases)
    func iconExists(section: Section) {
        #expect(UIImage(systemName: section.icon) != nil)
    }
}
