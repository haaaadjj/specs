import Foundation
import SQLite3
import SpecsCore

// Scoped to the repository actor. Statements never leave this adapter.
final class SQLiteConnection {
    private let database: OpaquePointer

    init(url: URL) throws {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil)
        guard status == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            throw LibraryFolderError.storageUnavailable
        }
        database = handle
        try check(sqlite3_busy_timeout(database, 3_000))
    }

    func configure() throws {
        try execute("PRAGMA foreign_keys = ON")
        // Reject newer stores before changing journal mode or writing schema.
        _ = try schemaVersion()
        try execute("PRAGMA journal_mode = WAL")
        try transaction {
            guard try schemaVersion() == 0 else { return }
            try execute("""
                CREATE TABLE folder (
                    id TEXT PRIMARY KEY NOT NULL,
                    parent_id TEXT REFERENCES folder(id) ON DELETE RESTRICT,
                    name TEXT NOT NULL,
                    sort_order INTEGER NOT NULL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    CHECK (parent_id IS NULL OR parent_id <> id)
                )
                """)
            try execute("CREATE INDEX folder_parent ON folder(parent_id)")
            try execute("PRAGMA user_version = 1")
        }
    }

    private func schemaVersion() throws -> Int32 {
        let version = try query("PRAGMA user_version") { sqlite3_column_int($0, 0) }.first
        guard let version else { throw LibraryFolderError.storageUnavailable }
        guard version <= 1 else { throw LibraryFolderError.unsupportedSchema }
        return version
    }

    deinit {
        sqlite3_close(database)
    }

    enum Value {
        case text(String), integer(Int64), real(Double), null

        init(_ id: UUID?) {
            self = id.map { .text($0.uuidString) } ?? .null
        }
    }

    func transaction<T>(_ change: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let value = try change()
            try execute("COMMIT")
            return value
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func execute(_ sql: String, _ values: [Value] = []) throws {
        try withStatement(sql, values) { statement in
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW { status = sqlite3_step(statement) }
            guard status == SQLITE_DONE else { throw LibraryFolderError.storageUnavailable }
        }
    }

    func query<T>(_ sql: String, _ values: [Value] = [], row: (OpaquePointer) throws -> T) throws -> [T] {
        try withStatement(sql, values) { statement in
            var rows: [T] = []
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                rows.append(try row(statement))
                status = sqlite3_step(statement)
            }
            guard status == SQLITE_DONE else { throw LibraryFolderError.storageUnavailable }
            return rows
        }
    }

    static func text(_ statement: OpaquePointer, at index: Int32) -> String? {
        sqlite3_column_text(statement, index).map { String(cString: $0) }
    }

    private func withStatement<T>(
        _ sql: String, _ values: [Value], _ run: (OpaquePointer) throws -> T
    ) throws -> T {
        var handle: OpaquePointer?
        try check(sqlite3_prepare_v2(database, sql, -1, &handle, nil))
        guard let statement = handle else { throw LibraryFolderError.storageUnavailable }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            let result: Int32
            switch value {
            case .text(let text):
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                result = sqlite3_bind_text(statement, position, text, -1, transient)
            case .integer(let integer): result = sqlite3_bind_int64(statement, position, integer)
            case .real(let real): result = sqlite3_bind_double(statement, position, real)
            case .null: result = sqlite3_bind_null(statement, position)
            }
            try check(result)
        }
        return try run(statement)
    }

    private func check(_ code: Int32) throws {
        guard code == SQLITE_OK else { throw LibraryFolderError.storageUnavailable }
    }
}
