import Foundation
import SQLite3

struct SQLiteError: Error {
    let code: Int32
    let message: String
    var isUnreadable: Bool { code == SQLITE_NOTADB || code == SQLITE_CORRUPT }
}

/// The few SQLite calls the history needs. Use from one queue only.
final class SQLiteDatabase {
    enum Value {
        case text(String?), int(Int), real(Double?), blob(Data?)
    }

    struct Row {
        fileprivate let statement: OpaquePointer

        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
        func real(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
        func date(_ column: Int32) -> Date? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : Date(timeIntervalSinceReferenceDate: real(column))
        }
        func text(_ column: Int32) -> String? { blob(column).map { String(decoding: $0, as: UTF8.self) } }
        func blob(_ column: Int32) -> Data? {
            guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
            guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
        }
    }

    private var handle: OpaquePointer?

    init(path: String) throws {
        let code = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard code == SQLITE_OK else {
            let error = lastError
            sqlite3_close_v2(handle)
            throw error
        }
        sqlite3_busy_timeout(handle, 2000)
    }

    deinit { sqlite3_close_v2(handle) }

    private var lastError: SQLiteError {
        SQLiteError(code: sqlite3_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
    }

    func run(_ sql: String, _ values: [Value] = []) throws { _ = try query(sql, values) { _ in } }

    func query<T>(_ sql: String, _ values: [Value] = [], _ transform: (Row) -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw lastError }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() { bind(value, to: statement, at: Int32(index + 1)) }
        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(transform(Row(statement: statement)))
            case SQLITE_DONE: return rows
            default: throw lastError
            }
        }
    }

    func transaction(_ work: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try work()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    private func bind(_ value: Value, to statement: OpaquePointer, at index: Int32) {
        // Tells SQLite to copy the bytes, since ours only live for this call.
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        switch value {
        case .int(let number): sqlite3_bind_int64(statement, index, Int64(number))
        case .real(let number?): sqlite3_bind_double(statement, index, number)
        case .text(let text?): sqlite3_bind_text(statement, index, text, Int32(text.utf8.count), copy)
        case .blob(let data?):
            data.withUnsafeBytes { bytes in
                _ = data.isEmpty ? sqlite3_bind_zeroblob(statement, index, 0) : sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(data.count), copy)
            }
        case .text(nil), .real(nil), .blob(nil): sqlite3_bind_null(statement, index)
        }
    }
}
