import Foundation
import SQLite3

internal final class LLDB {
    private var db: OpaquePointer?
    private let lock = NSLock()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init?(_ path: String) {
        let dbPath = path.hasSuffix(".sqlite3") ? path : "\(path).sqlite3"
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(dbPath, &handle, flags, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        self.db = handle

        let setupSQL = """
        PRAGMA journal_mode=WAL;
        PRAGMA synchronous=NORMAL;
        CREATE TABLE IF NOT EXISTS kv (
            k TEXT PRIMARY KEY NOT NULL,
            v TEXT NOT NULL
        );
        """
        if sqlite3_exec(handle, setupSQL, nil, nil, nil) != SQLITE_OK {
            sqlite3_close(handle)
            self.db = nil
            return nil
        }
    }

    deinit {
        self.close()
    }

    func close() {
        self.lock.lock()
        defer { self.lock.unlock() }
        if let db = self.db {
            sqlite3_close_v2(db)
            self.db = nil
        }
    }

    func keys(_ prefix: String) -> [String]? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return nil }

        let sql = "SELECT k FROM kv WHERE k >= ?1 AND k < ?2;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }

        let upper = Self.prefixUpperBound(prefix)
        sqlite3_bind_text(stmt, 1, prefix, -1, self.transient)
        sqlite3_bind_text(stmt, 2, upper, -1, self.transient)

        var result: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0) {
                result.append(String(cString: cStr))
            }
        }
        return result
    }

    @discardableResult
    func insert(_ key: String, value: String) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return false }

        let sql = "INSERT OR REPLACE INTO kv (k, v) VALUES (?1, ?2);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, key, -1, self.transient)
        sqlite3_bind_text(stmt, 2, value, -1, self.transient)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    @discardableResult
    func insertMany(_ values: [String: String]) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return false }
        guard !values.isEmpty else { return true }

        guard sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else { return false }
        let sql = "INSERT OR REPLACE INTO kv (k, v) VALUES (?1, ?2);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            return false
        }
        defer { sqlite3_finalize(stmt) }

        for (key, value) in values {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, key, -1, self.transient)
            sqlite3_bind_text(stmt, 2, value, -1, self.transient)
            if sqlite3_step(stmt) != SQLITE_DONE {
                sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                return false
            }
        }
        return sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK
    }

    func findOne(_ key: String) -> String? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return nil }

        let sql = "SELECT v FROM kv WHERE k = ?1 LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, key, -1, self.transient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) else {
            return nil
        }
        return String(cString: cStr).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func findRange(_ prefix: String, from start: String, to end: String) -> [String: String]? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return nil }

        let sql = "SELECT k, v FROM kv WHERE k >= ?1 AND k < ?2;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, start, -1, self.transient)
        sqlite3_bind_text(stmt, 2, end, -1, self.transient)

        var result: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let kPtr = sqlite3_column_text(stmt, 0),
                  let vPtr = sqlite3_column_text(stmt, 1) else {
                continue
            }
            let k = String(cString: kPtr)
            if k.hasPrefix(prefix) {
                result[k] = String(cString: vPtr)
            }
        }
        return result
    }

    @discardableResult
    func deleteMany(_ keys: [String]) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return false }
        guard !keys.isEmpty else { return true }

        guard sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else { return false }
        let sql = "DELETE FROM kv WHERE k = ?1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            return false
        }
        defer { sqlite3_finalize(stmt) }

        for key in keys {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, key, -1, self.transient)
            if sqlite3_step(stmt) != SQLITE_DONE {
                sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                return false
            }
        }
        return sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK
    }

    @discardableResult
    func delete(before prefix: String, timestamp: String) -> Bool {
        guard let allKeys = self.keys(prefix) else { return false }
        let stale = allKeys.filter { key in
            guard let sep = key.lastIndex(of: "@") else { return false }
            let ts = String(key[key.index(after: sep)...])
            return ts < timestamp
        }
        return self.deleteMany(stale)
    }

    func compactIfNeeded() {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let db = self.db else { return }
        sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
    }

    private static func prefixUpperBound(_ prefix: String) -> String {
        return prefix + "\u{10FFFF}"
    }
}
