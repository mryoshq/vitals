import Foundation
import Testing
@testable import Kit

struct RelayBridgeTests {
    @Test func ingestEndpointNormalizesURLVariants() {
        #expect(
            RelayBridge.ingestEndpoint(from: "https://vitals.tailnet.ts.net")?.absoluteString
            == "https://vitals.tailnet.ts.net/api/ingest/vitals"
        )
        #expect(
            RelayBridge.ingestEndpoint(from: " https://vitals.tailnet.ts.net/// ")?.absoluteString
            == "https://vitals.tailnet.ts.net/api/ingest/vitals"
        )
        #expect(
            RelayBridge.ingestEndpoint(from: "http://127.0.0.1:8787/api/ingest/vitals")?.absoluteString
            == "http://127.0.0.1:8787/api/ingest/vitals"
        )
        #expect(RelayBridge.ingestEndpoint(from: "") == nil)
        #expect(RelayBridge.ingestEndpoint(from: "ftp://example.com") == nil)
        #expect(RelayBridge.ingestEndpoint(from: "not a url") == nil)
    }

    @Test func pushIntervalAdaptsToBatteryState() {
        #expect(RelayBridge.intervalSeconds(onBattery: false) == 3)
        #expect(RelayBridge.intervalSeconds(onBattery: true) == 10)
    }

    @Test func snapshotJSONMatchesRelayServerContract() throws {
        let fixedDate = ISO8601DateFormatter().date(from: "2026-12-24T12:00:00Z")!
        let snapshot = RelayVitalsSnapshot(
            host: "MacBook Pro",
            sentAt: fixedDate,
            cpu: RelayCPUSnapshot(total: 42.5, user: 31.0, system: 11.5, tempC: 67.4),
            gpu: RelayGPUSnapshot(utilization: 58.2, tempC: 64.1, powerW: 12.8),
            ram: RelayRAMSnapshot(usedGB: 14.2, totalGB: 18.0, percent: 78.9, pressure: "normal", swapGB: 0.4),
            fans: [
                RelayFanSnapshot(
                    id: 0,
                    name: "Left Fan",
                    rpm: 2400,
                    minRpm: 1350,
                    maxRpm: 5349,
                    mode: "curve",
                    curveSensor: "Average CPU",
                    curveStartC: 55,
                    curveMaxC: 85
                )
            ],
            battery: RelayBatterySnapshot(present: true, percent: 84, charging: true, watts: 22.5, tempC: 31.2),
            network: RelayNetworkSnapshot(downBps: 1_250_000, upBps: 240_000),
            disk: RelayDiskSnapshot(usedPercent: 61.5, freeGB: 192.4, readBps: 4_000_000, writeBps: 1_500_000),
            remoteControlEnabled: false
        )

        let data = try RelayBridge.makeEncoder().encode(snapshot)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(obj?["host"] as? String == "MacBook Pro")
        #expect(obj?["remoteControlEnabled"] as? Bool == false)
        #expect((obj?["cpu"] as? [String: Any])?["tempC"] as? Double == 67.4)
        #expect((obj?["ram"] as? [String: Any])?["pressure"] as? String == "normal")
        #expect(((obj?["fans"] as? [[String: Any]])?.first)?["curveSensor"] as? String == "Average CPU")
        #expect((obj?["battery"] as? [String: Any])?["percent"] as? Int == 84)
        #expect((obj?["disk"] as? [String: Any])?["freeGB"] as? Double == 192.4)
    }

    @Test func ingestResponseDecodesFanCommandAndValidatesAction() throws {
        let json = """
        {"ok":true,"command":{"id":"cmd-42","action":"curve","fanId":-1}}
        """.data(using: .utf8)!
        let resp = try RelayBridge.makeDecoder().decode(RelayIngestResponse.self, from: json)
        #expect(resp.ok == true)
        #expect(resp.command?.id == "cmd-42")
        #expect(resp.command?.action == "curve")
        #expect(resp.command?.fanId == -1)
        #expect(resp.command?.isValidAction == true)

        let badCmd = RelayFanCommand(id: "cmd-99", action: "off", fanId: 0)
        #expect(badCmd.isValidAction == false)
    }

    @Test func parsesTopProcessesWithBasenameOnlyAndSortsByCPUAndRAM() {
        let sample = """
          101  12.4   204800 /Applications/Vitals.app/Contents/MacOS/Vitals
          202 184.6   512000 swift-frontend
          303   4.2  2097152 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
          404   0.5    65536 /usr/sbin/WindowServer
        """
        let parsed = RelayBridge.parseTopProcessesOutput(sample, limit: 2)
        #expect(parsed.topCpu.count == 2)
        #expect(parsed.topCpu[0].name == "swift-frontend")
        #expect(parsed.topCpu[0].cpuPercent == 184.6)
        #expect(parsed.topRam[0].name == "Google Chrome")
        #expect(parsed.topRam[0].memMB == 2048.0)
    }
}
