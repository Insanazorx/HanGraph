import CSQLite
import Foundation

public struct StorageError: LocalizedError, Sendable {
    public let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

enum SQLValue: Codable {
    case text(String), integer(Int), real(Double), null

    var string: String {
        if case let .text(value) = self { return value }
        return ""
    }

    var int: Int {
        if case let .integer(value) = self { return value }
        return 0
    }

    var double: Double {
        switch self {
        case let .real(value): value
        case let .integer(value): Double(value)
        default: 0
        }
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

final class SQLite {
    private let handle: OpaquePointer

    init(url: URL, readOnly: Bool = false) throws {
        var connection: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let status = sqlite3_open_v2(url.path, &connection, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let connection else {
            if let connection { sqlite3_close(connection) }
            throw StorageError("Could not open \(url.lastPathComponent) (\(status)).")
        }
        handle = connection
        sqlite3_busy_timeout(handle, 3000)
        try script("PRAGMA foreign_keys = ON;")
    }

    deinit { sqlite3_close(handle) }

    func script(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    @discardableResult
    func run(_ sql: String, _ values: [SQLValue] = []) throws -> Int {
        _ = try query(sql, values)
        return Int(sqlite3_changes(handle))
    }

    func query(_ sql: String, _ values: [SQLValue] = []) throws -> [[SQLValue]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw error()
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let status: Int32
            switch value {
            case let .text(string):
                status = string.withCString {
                    sqlite3_bind_text(statement, index, $0, Int32(string.utf8.count), transient)
                }
            case let .integer(number): status = sqlite3_bind_int64(statement, index, Int64(number))
            case let .real(number): status = sqlite3_bind_double(statement, index, number)
            case .null: status = sqlite3_bind_null(statement, index)
            }
            guard status == SQLITE_OK else { throw error() }
        }
        var rows: [[SQLValue]] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            rows.append((0..<sqlite3_column_count(statement)).map { index in
                switch sqlite3_column_type(statement, index) {
                case SQLITE_INTEGER: .integer(Int(sqlite3_column_int64(statement, index)))
                case SQLITE_FLOAT: .real(sqlite3_column_double(statement, index))
                case SQLITE_TEXT: .text(String(decoding: UnsafeBufferPointer(
                    start: sqlite3_column_text(statement, index),
                    count: Int(sqlite3_column_bytes(statement, index))
                ), as: UTF8.self))
                default: .null
                }
            })
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw error() }
        return rows
    }

    func transaction<T>(_ operation: () throws -> T) throws -> T {
        try script("BEGIN IMMEDIATE;")
        do {
            let result = try operation()
            try script("COMMIT;")
            return result
        } catch {
            try? script("ROLLBACK;")
            throw error
        }
    }

    private func error() -> StorageError {
        StorageError(String(cString: sqlite3_errmsg(handle)))
    }
}
