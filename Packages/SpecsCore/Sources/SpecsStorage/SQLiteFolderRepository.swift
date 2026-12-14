import Darwin
import Foundation
import SQLite3
import SpecsCore

public actor SQLiteFolderRepository: FolderRepository {
    private let libraryDirectory: URL?
    private var connection: SQLiteConnection?

    public init(libraryDirectory: URL? = nil) {
        self.libraryDirectory = libraryDirectory
    }

    public func folders() throws -> [LibraryFolder] {
        try database().query(
            "SELECT id, parent_id, name, sort_order, created_at, updated_at FROM folder ORDER BY sort_order, id",
            row: Self.decode
        )
    }

    public func createFolder(named name: String, in parentID: UUID?) throws -> LibraryFolder {
        let name = try LibraryFolderError.validatedName(name)
        let db = try database()
        return try db.transaction {
            try requireParent(parentID, in: db)
            let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970)
            let order = try db.query("SELECT COALESCE(MAX(sort_order), 0) + 1 FROM folder") {
                sqlite3_column_int64($0, 0)
            }
            guard let sortOrder = order.first else { throw LibraryFolderError.storageUnavailable }
            let folder = LibraryFolder(
                id: UUID(), parentID: parentID, name: name, sortOrder: sortOrder, createdAt: now, updatedAt: now
            )
            try insert(folder, in: db)
            return folder
        }
    }

    public func renameFolder(_ id: UUID, to name: String) throws {
        let name = try LibraryFolderError.validatedName(name)
        let db = try database()
        try db.transaction {
            _ = try folder(id, in: db)
            try db.execute(
                "UPDATE folder SET name = ?, updated_at = ? WHERE id = ?",
                [.text(name), .real(Date().timeIntervalSince1970), .init(id)]
            )
        }
    }

    public func moveFolder(_ id: UUID, to parentID: UUID?) throws {
        let db = try database()
        try db.transaction {
            let current = try folder(id, in: db)
            guard current.parentID != parentID else { return }
            try requireParent(parentID, in: db)
            let cycle = try db.query("""
                WITH RECURSIVE ancestors(id, parent_id) AS (
                    SELECT id, parent_id FROM folder WHERE id = ?
                    UNION
                    SELECT folder.id, folder.parent_id FROM folder JOIN ancestors ON folder.id = ancestors.parent_id
                )
                SELECT 1 FROM ancestors WHERE id = ?
                """, [.init(parentID), .init(id)]) { _ in true }
            guard cycle.isEmpty else { throw LibraryFolderError.cycle }
            try db.execute(
                "UPDATE folder SET parent_id = ?, updated_at = ? WHERE id = ?",
                [.init(parentID), .real(Date().timeIntervalSince1970), .init(id)]
            )
        }
    }

    public func removeEmptyFolder(_ id: UUID) throws -> LibraryFolder {
        let db = try database()
        return try db.transaction {
            let current = try folder(id, in: db)
            let children = try db.query("SELECT 1 FROM folder WHERE parent_id = ? LIMIT 1", [.init(id)]) { _ in true }
            guard children.isEmpty else { throw LibraryFolderError.notEmpty }
            try db.execute("DELETE FROM folder WHERE id = ?", [.init(id)])
            return current
        }
    }

    public func restoreFolder(_ folder: LibraryFolder) throws {
        _ = try LibraryFolderError.validatedName(folder.name)
        let db = try database()
        try db.transaction {
            try requireParent(folder.parentID, in: db)
            let existing = try db.query("SELECT 1 FROM folder WHERE id = ?", [.init(folder.id)]) { _ in true }
            guard existing.isEmpty else { throw LibraryFolderError.alreadyExists }
            try insert(folder, in: db)
        }
    }

    private func database() throws -> SQLiteConnection {
        if let connection { return connection }
        let files = FileManager.default
        let root: URL
        if let libraryDirectory {
            root = libraryDirectory
        } else {
            do {
                root = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true).appending(path: "specs", directoryHint: .isDirectory)
            } catch {
                throw LibraryFolderError.storageUnavailable
            }
        }
        let directory = root.appending(path: "DB", directoryHint: .isDirectory)
        do {
            for candidate in [root, directory] {
                if (try? files.destinationOfSymbolicLink(atPath: candidate.path)) != nil {
                    throw LibraryFolderError.storageUnavailable
                }
                try files.createDirectory(at: candidate, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
                let values = try candidate.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else {
                    throw LibraryFolderError.storageUnavailable
                }
            }
            for name in ["library.sqlite", "library.sqlite-wal", "library.sqlite-shm", "library.sqlite-journal"] {
                let candidate = directory.appending(path: name)
                if (try? files.destinationOfSymbolicLink(atPath: candidate.path)) != nil {
                    throw LibraryFolderError.storageUnavailable
                }
            }
        } catch {
            throw LibraryFolderError.storageUnavailable
        }
        // SQLite no-follow rejects the trusted /var alias too. Keep no-follow on the database itself.
        guard let path = realpath(directory.path, nil) else { throw LibraryFolderError.storageUnavailable }
        defer { free(path) }
        let volumePath = URL(fileURLWithPath: String(cString: path), isDirectory: true)
        let opened = try SQLiteConnection(url: volumePath.appending(path: "library.sqlite"))
        try opened.configure()
        connection = opened
        return opened
    }

    private func requireParent(_ id: UUID?, in db: SQLiteConnection) throws {
        guard let id else { return }
        let matches = try db.query("SELECT 1 FROM folder WHERE id = ?", [.init(id)]) { _ in true }
        guard !matches.isEmpty else { throw LibraryFolderError.missingParent }
    }

    private func folder(_ id: UUID, in db: SQLiteConnection) throws -> LibraryFolder {
        let rows = try db.query(
            "SELECT id, parent_id, name, sort_order, created_at, updated_at FROM folder WHERE id = ?",
            [.init(id)], row: Self.decode
        )
        guard let folder = rows.first else { throw LibraryFolderError.missingFolder }
        return folder
    }

    private func insert(_ folder: LibraryFolder, in db: SQLiteConnection) throws {
        try db.execute(
            "INSERT INTO folder(id, parent_id, name, sort_order, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)",
            [.init(folder.id), .init(folder.parentID), .text(folder.name), .integer(folder.sortOrder),
             .real(folder.createdAt.timeIntervalSince1970), .real(folder.updatedAt.timeIntervalSince1970)]
        )
    }

    private static func decode(_ row: OpaquePointer) throws -> LibraryFolder {
        guard let id = SQLiteConnection.text(row, at: 0).flatMap(UUID.init(uuidString:)),
              let name = SQLiteConnection.text(row, at: 2) else { throw LibraryFolderError.storageUnavailable }
        let parent = SQLiteConnection.text(row, at: 1)
        let parentID = parent.flatMap(UUID.init(uuidString:))
        guard parent == nil || parentID != nil else { throw LibraryFolderError.storageUnavailable }
        return LibraryFolder(
            id: id, parentID: parentID, name: name, sortOrder: sqlite3_column_int64(row, 3),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(row, 5))
        )
    }
}
