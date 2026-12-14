import Darwin
import Foundation
import SQLite3
enum SQLiteStoreError: LocalizedError {
    case unavailable, unsupportedSchema

    var errorDescription: String? {
        switch self {
        case .unavailable: "The library could not be saved or read. Check that storage is available and try again."
        case .unsupportedSchema: "This library was created with a newer version of specs."
        }
    }
}

// Scoped to the repository actor. Statements never leave this adapter.
final class SQLiteConnection {
    private let database: OpaquePointer

    static func library(at root: URL) throws -> SQLiteConnection {
        let files = FileManager.default
        let directory = root.appending(path: "DB", directoryHint: .isDirectory)
        for candidate in [root, directory] {
            guard (try? files.destinationOfSymbolicLink(atPath: candidate.path)) == nil
            else { throw SQLiteStoreError.unavailable }
            try files.createDirectory(at: candidate, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            let values = try candidate.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true
            else { throw SQLiteStoreError.unavailable }
        }
        for name in ["library.sqlite", "library.sqlite-wal", "library.sqlite-shm", "library.sqlite-journal"] {
            guard (try? files.destinationOfSymbolicLink(atPath: directory.appending(path: name).path)) == nil
            else { throw SQLiteStoreError.unavailable }
        }
        guard let path = realpath(directory.path, nil) else { throw SQLiteStoreError.unavailable }
        defer { free(path) }
        let volumePath = URL(fileURLWithPath: String(cString: path), isDirectory: true)
        let opened = try SQLiteConnection(url: volumePath.appending(path: "library.sqlite"))
        try opened.configure()
        return opened
    }

    init(url: URL) throws {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil)
        guard status == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            throw SQLiteStoreError.unavailable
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
            let version = try schemaVersion()
            if version == 0 {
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
            }
            if version < 2 {
                try execute("""
                    CREATE TABLE source (
                        id TEXT PRIMARY KEY NOT NULL,
                        folder_id TEXT NOT NULL REFERENCES folder(id) ON DELETE RESTRICT,
                        original_name TEXT NOT NULL,
                        type TEXT NOT NULL,
                        hash TEXT NOT NULL,
                        byte_count INTEGER NOT NULL,
                        imported_at REAL NOT NULL,
                        state TEXT NOT NULL CHECK(state IN ('imported', 'missing'))
                    )
                    """)
                try execute("CREATE INDEX source_hash ON source(hash, imported_at, id)")
                try execute("PRAGMA user_version = 2")
            }
            if version < 3 {
                try execute("""
                    CREATE TABLE IF NOT EXISTS reading (
                        source_id TEXT PRIMARY KEY NOT NULL REFERENCES source(id),
                        revision TEXT NOT NULL, snapshot TEXT NOT NULL
                    )
                    """)
                try execute("PRAGMA user_version = 3")
            }
            if version < 4 {
                try execute("""
                    CREATE TABLE IF NOT EXISTS reviewer (
                        id TEXT PRIMARY KEY NOT NULL, folder_id TEXT NOT NULL REFERENCES folder(id),
                        revision INTEGER NOT NULL, updated REAL NOT NULL, snapshot TEXT NOT NULL
                    )
                    """)
                try execute("""
                    CREATE TABLE IF NOT EXISTS history (
                        reviewer_id TEXT NOT NULL REFERENCES reviewer(id), revision INTEGER NOT NULL,
                        saved REAL NOT NULL, snapshot TEXT NOT NULL, PRIMARY KEY(reviewer_id, revision)
                    )
                    """)
                try execute("PRAGMA user_version = 4")
            }
            if version < 5 {
                try execute("CREATE TABLE IF NOT EXISTS preset (id TEXT PRIMARY KEY NOT NULL, snapshot TEXT NOT NULL)")
                try execute("PRAGMA user_version = 5")
            }
            if version < 6 {
                try execute("CREATE TABLE IF NOT EXISTS trash (item TEXT PRIMARY KEY NOT NULL, removed REAL NOT NULL)")
                try execute("PRAGMA user_version = 6")
            }
        }
    }

    private func schemaVersion() throws -> Int32 {
        let version = try query("PRAGMA user_version") { sqlite3_column_int($0, 0) }.first
        guard let version else { throw SQLiteStoreError.unavailable }
        guard version <= 6 else { throw SQLiteStoreError.unsupportedSchema }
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
            guard status == SQLITE_DONE else { throw SQLiteStoreError.unavailable }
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
            guard status == SQLITE_DONE else { throw SQLiteStoreError.unavailable }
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
        guard let statement = handle else { throw SQLiteStoreError.unavailable }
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
        guard code == SQLITE_OK else { throw SQLiteStoreError.unavailable }
    }
}
