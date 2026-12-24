import Foundation
import Testing
@testable import Kit

struct SQLiteKVStoreTests {
    @Test func insertFindRangeAndPrune() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vitals-kv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try #require(LLDB(dir.appendingPathComponent("test").path))
        defer { store.close() }

        #expect(store.insert("CPU@LoadReader", value: "{\"usage\":0.42}"))
        #expect(store.findOne("CPU@LoadReader") == "{\"usage\":0.42}")

        let inserted = store.insertMany([
            "history@v2@CPU@0001": "a",
            "history@v2@CPU@0002": "b",
            "history@v2@CPU@0003": "c",
            "history@v2@GPU@0002": "g"
        ])
        #expect(inserted)

        let range = try #require(store.findRange("history@v2@CPU@", from: "history@v2@CPU@0001", to: "history@v2@CPU@0003"))
        #expect(range.keys.sorted() == ["history@v2@CPU@0001", "history@v2@CPU@0002"])

        #expect(store.delete(before: "history@", timestamp: "0003"))
        #expect(store.findOne("history@v2@CPU@0001") == nil)
        #expect(store.findOne("history@v2@CPU@0002") == nil)
        #expect(store.findOne("history@v2@GPU@0002") == nil)
        #expect(store.findOne("history@v2@CPU@0003") == "c")
        #expect(store.findOne("CPU@LoadReader") == "{\"usage\":0.42}")
    }
}
