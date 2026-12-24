import Foundation
import Testing
import Kit

struct KitTests {
    @Test func isNewestVersionRelease() {
        #expect(!isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.11.0"))
        #expect(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.11.1"))
        #expect(!isNewestVersion(currentVersion: "v2.11.1", latestVersion: "v2.11.0"))
        #expect(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.12.0"))
        #expect(!isNewestVersion(currentVersion: "v2.12.0", latestVersion: "v2.11.5"))
        #expect(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v3.0.0"))
        #expect(!isNewestVersion(currentVersion: "v3.0.0", latestVersion: "v2.99.99"))
    }

    @Test func isNewestVersionBeta() {
        #expect(!isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.0-beta1"))
        #expect(!isNewestVersion(currentVersion: "v2.11.0-beta2", latestVersion: "v2.11.0-beta1"))
        #expect(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.0-beta2"))
        #expect(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.0"))
        #expect(!isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.10.9"))
        #expect(!isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.11.1-beta1"))
        #expect(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.1-beta1"))
    }

    @Test func isNewestVersionMalformed() {
        #expect(!isNewestVersion(currentVersion: "v3", latestVersion: "v3.0.0"))
        #expect(isNewestVersion(currentVersion: "v3", latestVersion: "v3.0.1"))
        #expect(!isNewestVersion(currentVersion: "v3.0", latestVersion: "v3.0.0"))
        #expect(!isNewestVersion(currentVersion: "", latestVersion: ""))
    }

    @Test func processListTruncatedUTF8() {
        let arguments = ["42 龙猫云-官\\346\\226 12.5\n43 Usługa 10.0\n"]
        #expect(process(path: "/usr/bin/printf", arguments: arguments) == nil)
        #expect(processList(path: "/usr/bin/printf", arguments: arguments) == "42 龙猫云-官\u{FFFD} 12.5\n43 Usługa 10.0\n")
    }

    @Test func processEnvironment() {
        let environment = ["VITALS_TEST": "Usługa"]
        #expect(process(path: "/usr/bin/printenv", arguments: ["VITALS_TEST"], environment: environment, timeout: 5) == "Usługa\n")
    }

    @Test func unitsGetReadableSpeedByte() {
        #expect(Units(bytes: 0).getReadableSpeed(base: .byte) == "0 KB/s")
        #expect(Units(bytes: 999).getReadableSpeed(base: .byte) == "0 KB/s")
        #expect(Units(bytes: 1_000).getReadableSpeed(base: .byte) == "1 KB/s")
        #expect(Units(bytes: 500_000).getReadableSpeed(base: .byte) == "500 KB/s")
        #expect(Units(bytes: 2_500_000).getReadableSpeed(base: .byte) == "2.5 MB/s")
        #expect(Units(bytes: 150_000_000).getReadableSpeed(base: .byte) == "150 MB/s")
        #expect(Units(bytes: 2_000_000_000).getReadableSpeed(base: .byte) == "2.0 GB/s")
        #expect(Units(bytes: 2_000_000_000_000).getReadableSpeed(base: .byte) == "2.0 TB/s")
        #expect(Units(bytes: -5).getReadableSpeed(base: .byte) == "0 KB/s")
    }

    @Test func unitsGetReadableSpeedBitAndFixed() {
        #expect(Units(bytes: 50_000).getReadableSpeed(base: .bit) == "400 Kb/s")
        #expect(Units(bytes: 500_000).getReadableSpeed(base: .bit) == "4.0 Mb/s")
        #expect(Units(bytes: 500_000).getReadableSpeed(base: .byte, unit: "MB") == "0.50 MB/s")
        #expect(Units(bytes: 500_000).getReadableSpeed(base: .bit, unit: "MB") == "4.00 Mb/s")
        #expect(Units(bytes: 1_250_000_000).getReadableSpeed(base: .byte, unit: "GB") == "1.25 GB/s")
    }
}
