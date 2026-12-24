import Foundation
import Testing
@testable import Disk

struct DiskTests {
    @Test func diskCounterValidation() {
        for value: Any? in [nil, "123", NSNumber(value: true), NSNumber(value: -1), NSNumber(value: 1.5), NSNumber(value: Double.nan), NSNumber(value: Double.infinity)] {
            let activity = ActivityReader.activity(value, previous: 0, elapsed: 1)
            #expect(activity.bytes == nil)
            #expect(activity.rate == 0)
        }
        #expect(ActivityReader.activity(NSNumber(value: UInt64.max), previous: nil, elapsed: 1).bytes == UInt64.max)
    }

    @Test func diskRatesUseElapsedTimeAndAcceptZeroBaseline() {
        let first = ActivityReader.activity(NSNumber(value: 0), previous: nil, elapsed: 0)
        #expect(first.bytes == 0)
        let second = ActivityReader.activity(NSNumber(value: 5_000), previous: first.bytes, elapsed: 2.5)
        #expect(second.rate == 2_000)
        #expect(second.bytes == 5_000)
    }

    @Test func diskCounterFailureAndRegressionRecover() {
        let failed = ActivityReader.activity(nil, previous: 100, elapsed: 1)
        let write = ActivityReader.activity(NSNumber(value: 200), previous: 100, elapsed: 1)
        #expect(write.rate == 100)

        let recovering = ActivityReader.activity(NSNumber(value: 1_000), previous: failed.bytes, elapsed: 1)
        #expect(recovering.rate == 0)
        let recovered = ActivityReader.activity(NSNumber(value: 1_100), previous: recovering.bytes, elapsed: 1)
        #expect(recovered.rate == 100)

        let reset = ActivityReader.activity(NSNumber(value: 50), previous: 1_000, elapsed: 1)
        #expect(reset.rate == 0)
        #expect(ActivityReader.activity(NSNumber(value: 100), previous: reset.bytes, elapsed: 1).rate == 50)
    }

    @Test func diskLargeCountersAndCachedDriveDecoding() throws {
        let read = ActivityReader.activity(NSNumber(value: UInt64.max), previous: UInt64.max - 100, elapsed: 0.000000001)
        let write = ActivityReader.activity(NSNumber(value: UInt64.max), previous: 0, elapsed: 0.000000001)
        #expect(read.rate == 100_000_000_000)
        #expect(write.rate == Int64.max)

        let data = try JSONEncoder().encode(drive(uuid: "volume", BSDName: "disk10s1"))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["parent"] = 123
        let decoded = try JSONDecoder().decode(drive.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.uuid == "volume")
        #expect(decoded.BSDName == "disk10s1")
    }
}
