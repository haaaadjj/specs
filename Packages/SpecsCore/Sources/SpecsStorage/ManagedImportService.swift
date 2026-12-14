import CryptoKit
import Darwin
import Foundation
import SQLite3
import SpecsCore

public actor ManagedImportService {
    enum Checkpoint: Sendable { case beforePromotion, afterPromotion }

    public struct Recovery: Equatable, Sendable {
        public let quarantinedCopies: Int
        public let missingOriginals: Int
    }

    private let directory: URL
    private let limits: ImportLimits
    private let checkpoint: @Sendable (Checkpoint) throws -> Void
    private let files = FileManager.default
    private var connection: SQLiteConnection?
    private var reconciled = false

    public init(libraryDirectory: URL, limits: ImportLimits = .init()) {
        directory = libraryDirectory
        self.limits = limits
        checkpoint = { _ in }
    }

    init(libraryDirectory: URL, limits: ImportLimits = .init(),
         checkpoint: @escaping @Sendable (Checkpoint) throws -> Void) {
        directory = libraryDirectory
        self.limits = limits
        self.checkpoint = checkpoint
    }

    public func importFile(
        _ source: URL, into folderID: UUID, duplicate: DuplicateImportChoice = .ask,
        progress: @Sendable (Int64, Int64) -> Void = { _, _ in }
    ) throws -> ManagedImportOutcome {
        try reportErrors {
            try Task.checkCancellation()
            guard source.isFileURL else { throw ManagedImportError.invalidSource }
            let suffix = source.pathExtension.lowercased()
            guard let type = ManagedDocumentType(rawValue: suffix == "markdown" ? "md" : suffix)
            else { throw ManagedImportError.unsupportedType }
            let db = try database()
            return try withImportLock {
                if !reconciled { _ = try reconcileLocked(db) }
                try requireFolder(folderID, db: db)
                let id = UUID()
                let staging = subdirectory("Staging").appending(path: id.uuidString)
                let target = subdirectory("Sources").appending(path: id.uuidString)
                try files.createDirectory(at: staging, withIntermediateDirectories: false,
                                          attributes: [.posixPermissions: 0o700])
                defer { try? files.removeItem(at: staging) }
                let stagedFile = staging.appending(path: "original")
                let (hash, count) = try copy(source, to: stagedFile, progress: progress)
                try ImportValidation.validate(stagedFile, type: type, bytes: count, limits: limits)
                let matches = try db.query(
                    "SELECT \(Self.columns) FROM source WHERE hash = ? AND state = 'imported' AND id NOT IN (SELECT item FROM trash) ORDER BY imported_at, id",
                    [.text(hash)], row: Self.decode
                ).filter { validOriginal($0.id) }
                switch duplicate {
                case .ask:
                    if let existing = matches.first { return .duplicate(existing) }
                case .reuse(let id):
                    guard let existing = matches.first(where: { $0.id == id })
                    else { throw ManagedImportError.duplicateUnavailable }
                    return .reused(existing)
                case .importAgain: break
                }
                let date = Date(timeIntervalSince1970: Date().timeIntervalSince1970)
                let inserted = ManagedSource(id: id, folderID: folderID, originalName: source.lastPathComponent,
                                             type: type, contentHash: hash, byteCount: Int64(count),
                                             importedAt: date, availability: .imported)
                var promoted = false
                do {
                    try db.transaction {
                        try requireFolder(folderID, db: db)
                        try checkpoint(.beforePromotion)
                        try Task.checkCancellation()
                        try files.moveItem(at: staging, to: target)
                        promoted = true
                        try checkpoint(.afterPromotion)
                        try Task.checkCancellation()
                        try db.execute("""
                            INSERT INTO source(id, folder_id, original_name, type, hash, byte_count, imported_at, state)
                            VALUES (?, ?, ?, ?, ?, ?, ?, 'imported')
                            """, [.init(id), .init(folderID), .text(inserted.originalName), .text(type.rawValue),
                                  .text(hash), .integer(Int64(count)), .real(date.timeIntervalSince1970)])
                    }
                } catch {
                    if promoted, let committed = try? sourceExists(id, db: db), !committed {
                        if error is CancellationError {
                            // The job still owns this uncommitted copy.
                            try? files.removeItem(at: target)
                        } else {
                            try? quarantine(target)
                        }
                    }
                    throw error
                }
                return .imported(inserted)
            }
        }
    }

    public func sources(in folderID: UUID, deleted: Bool = false) throws -> [ManagedSource] {
        try reportErrors {
            let db = try database()
            if !reconciled { _ = try withImportLock { try reconcileLocked(db) } }
            return try db.query(
                "SELECT \(Self.columns) FROM source WHERE folder_id = ? AND (id IN (SELECT item FROM trash)) = ? ORDER BY imported_at, id",
                [.init(folderID), .integer(deleted ? 1 : 0)], row: Self.decode
            )
        }
    }

    public func reconcile() throws -> Recovery {
        try reportErrors {
            let db = try database()
            return try withImportLock { try reconcileLocked(db) }
        }
    }

    private func reconcileLocked(_ db: SQLiteConnection) throws -> Recovery {
        let known = try db.query("SELECT \(Self.columns) FROM source", row: Self.decode)
        let ids = Set(known.map(\.id))
        var recovered = 0
        for place in ["Staging", "Sources"] {
            for child in try files.contentsOfDirectory(at: subdirectory(place), includingPropertiesForKeys: nil) {
                guard let id = UUID(uuidString: child.lastPathComponent) else { continue }
                if place == "Staging" || !ids.contains(id) {
                    try quarantine(child)
                    recovered += 1
                }
            }
        }
        let missing = Set(known.filter { !validOriginal($0.id) }.map(\.id))
        try db.transaction {
            for source in known {
                let state: ManagedSource.Availability = missing.contains(source.id) ? .missing : .imported
                if state != source.availability {
                    try db.execute("UPDATE source SET state = ? WHERE id = ?", [.text(state.rawValue), .init(source.id)])
                }
            }
        }
        reconciled = true
        return Recovery(quarantinedCopies: recovered, missingOriginals: missing.count)
    }

    private func copy(_ source: URL, to destination: URL, progress: (Int64, Int64) -> Void) throws -> (String, Int) {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let descriptor = Darwin.open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw errno == ELOOP ? ManagedImportError.invalidSource : ManagedImportError.sourceUnavailable
        }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? input.close() }
        var facts = stat()
        guard fstat(descriptor, &facts) == 0 else { throw ManagedImportError.sourceUnavailable }
        guard facts.st_mode & S_IFMT == S_IFREG else { throw ManagedImportError.invalidSource }
        guard facts.st_size <= limits.fileBytes else { throw ManagedImportError.inputTooLarge }
        guard files.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw ManagedImportError.storageUnavailable }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var count = 0
        var digest = SHA256()
        while true {
            try Task.checkCancellation()
            let data: Data
            do { data = try input.read(upToCount: 64 * 1_024) ?? Data() }
            catch { throw ManagedImportError.sourceUnavailable }
            guard !data.isEmpty else { break }
            guard data.count <= limits.fileBytes - count else { throw ManagedImportError.inputTooLarge }
            try output.write(contentsOf: data)
            digest.update(data: data)
            count += data.count
            progress(Int64(count), max(Int64(count), facts.st_size))
        }
        try output.synchronize()
        return (digest.finalize().map { String(format: "%02x", $0) }.joined(), count)
    }

    private func database() throws -> SQLiteConnection {
        if let connection { return connection }
        let opened = try SQLiteConnection.library(at: directory)
        for name in ["Staging", "Sources", "Recovery"] {
            let url = subdirectory(name)
            guard (try? files.destinationOfSymbolicLink(atPath: url.path)) == nil
            else { throw ManagedImportError.storageUnavailable }
            try files.createDirectory(at: url, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            guard validDirectory(url) else { throw ManagedImportError.storageUnavailable }
        }
        connection = opened
        return opened
    }

    private func withImportLock<T>(_ action: () throws -> T) throws -> T {
        let path = subdirectory("DB").appending(path: "import.lock").path
        let handle = Darwin.open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard handle >= 0 else { throw ManagedImportError.storageUnavailable }
        defer { Darwin.close(handle) }
        var facts = stat()
        guard fstat(handle, &facts) == 0, facts.st_mode & S_IFMT == S_IFREG,
              flock(handle, LOCK_EX | LOCK_NB) == 0 else { throw ManagedImportError.storageUnavailable }
        return try action()
    }

    private func quarantine(_ url: URL) throws {
        try files.moveItem(at: url, to: subdirectory("Recovery").appending(path: "\(url.lastPathComponent)-\(UUID())"))
    }

    private func subdirectory(_ name: String) -> URL { directory.appending(path: name, directoryHint: .isDirectory) }

    private func validDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink == false
    }

    private func validOriginal(_ id: UUID) -> Bool {
        let parent = subdirectory("Sources").appending(path: id.uuidString)
        guard validDirectory(parent) else { return false }
        let values = try? parent.appending(path: "original").resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values?.isRegularFile == true && values?.isSymbolicLink == false
    }

    private func requireFolder(_ id: UUID, db: SQLiteConnection) throws {
        guard try !db.query("SELECT 1 FROM folder WHERE id = ?", [.init(id)], row: { _ in true }).isEmpty
        else { throw ManagedImportError.missingFolder }
    }

    private func sourceExists(_ id: UUID, db: SQLiteConnection) throws -> Bool {
        try !db.query("SELECT 1 FROM source WHERE id = ?", [.init(id)], row: { _ in true }).isEmpty
    }

    private func reportErrors<T>(_ work: () throws -> T) throws -> T {
        do { return try work() }
        catch let error as ManagedImportError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch SQLiteStoreError.unsupportedSchema { throw ManagedImportError.unsupportedSchema }
        catch { throw ManagedImportError.storageUnavailable }
    }

    private static let columns = "id, folder_id, original_name, type, hash, byte_count, imported_at, state"

    private static func decode(_ row: OpaquePointer) throws -> ManagedSource {
        guard let id = SQLiteConnection.text(row, at: 0).flatMap(UUID.init(uuidString:)),
              let folder = SQLiteConnection.text(row, at: 1).flatMap(UUID.init(uuidString:)),
              let name = SQLiteConnection.text(row, at: 2),
              let type = SQLiteConnection.text(row, at: 3).flatMap(ManagedDocumentType.init(rawValue:)),
              let hash = SQLiteConnection.text(row, at: 4),
              let state = SQLiteConnection.text(row, at: 7).flatMap(ManagedSource.Availability.init(rawValue:))
        else { throw ManagedImportError.storageUnavailable }
        return ManagedSource(id: id, folderID: folder, originalName: name, type: type, contentHash: hash,
                             byteCount: sqlite3_column_int64(row, 5),
                             importedAt: Date(timeIntervalSince1970: sqlite3_column_double(row, 6)), availability: state)
    }
}

extension ManagedImportService {
    private func original(_ source: ManagedSource) throws -> URL {
        guard source.availability == .imported, validOriginal(source.id),
              try database().query("SELECT hash FROM source WHERE id = ? AND id NOT IN (SELECT item FROM trash)", [.init(source.id)],
                                   row: { SQLiteConnection.text($0, at: 0) ?? "" }).first == source.contentHash
        else { throw ManagedImportError.sourceUnavailable }
        let url = subdirectory("Sources").appending(path: source.id.uuidString).appending(path: "original")
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var count = 0
        while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
            try Task.checkCancellation()
            count += chunk.count
            guard count <= limits.fileBytes else { throw ManagedImportError.inputTooLarge }
            hash.update(data: chunk)
        }
        guard count == source.byteCount, hash.finalize().map({ String(format: "%02x", $0) }).joined() == source.contentHash
        else { throw ManagedImportError.sourceUnavailable }
        return url
    }

    public func reading(_ source: ManagedSource) throws -> Reading {
        try reportErrors {
            let db = try database()
            let values: [SQLiteConnection.Value] = [.init(source.id), .text(source.contentHash)]
            func stored() throws -> Reading? {
                try db.query("SELECT snapshot FROM reading WHERE source_id = ? AND revision = ?", values) { row in
                    let json = SQLiteConnection.text(row, at: 0) ?? ""
                    return try JSONDecoder().decode(Reading.self, from: Data(json.utf8))
                }.first
            }
            let url = try original(source)
            if let saved = try stored() { return saved }
            let result: Reading
            do { result = try Extraction.read(url, source: source, limits: limits) }
            catch is CancellationError { throw CancellationError() }
            catch let error as ManagedImportError { throw error }
            catch { throw ManagedImportError.malformedDocument }
            let json = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
            try Task.checkCancellation()
            return try db.transaction {
                if let existing = try stored() { return existing }
                try db.execute("INSERT INTO reading VALUES (?, ?, ?)", values + [.text(json)])
                return result
            }
        }
    }

    public func previewCopy(_ source: ManagedSource) throws -> URL {
        try reportErrors {
            let url = try original(source)
            let copy = files.temporaryDirectory.appending(path: UUID().uuidString + "." + source.type.rawValue)
            try files.copyItem(at: url, to: copy)
            return copy
        }
    }
}

extension ManagedImportService {
    public func reviewers(in folder: UUID, deleted: Bool = false) throws -> [Reviewer] {
        try database().query("SELECT snapshot FROM reviewer WHERE folder_id = ? AND (id IN (SELECT item FROM trash)) = ? ORDER BY updated DESC",
                             [.init(folder), .integer(deleted ? 1 : 0)], row: Self.decodeReviewer)
    }

    public func history(for id: UUID) throws -> [Reviewer] {
        try database().query("SELECT snapshot FROM history WHERE reviewer_id = ? ORDER BY revision DESC",
                             [.init(id)], row: Self.decodeReviewer)
    }

    private static func decodeReviewer(_ row: OpaquePointer) throws -> Reviewer {
        let json = SQLiteConnection.text(row, at: 0) ?? ""
        let value = try JSONDecoder().decode(Reviewer.self, from: Data(json.utf8))
        guard value.version == 1, !value.blocks.isEmpty else { throw SQLiteStoreError.unsupportedSchema }
        return value
    }

    public func save(_ value: Reviewer) throws -> Reviewer {
        let db = try database()
        var next = value
        next.revision += 1
        guard next.version == 1, !next.blocks.isEmpty, Set(next.blocks.map(\.id)).count == next.blocks.count
        else { throw SQLiteStoreError.unavailable }
        let data = try JSONEncoder().encode(next)
        guard data.count <= 16 * 1024 * 1024 else { throw ManagedImportError.inputTooLarge }
        let snapshot = String(decoding: data, as: UTF8.self)
        let fields: [SQLiteConnection.Value] = [.init(next.id), .init(next.folderID), .integer(Int64(next.revision)),
                                                .real(Date().timeIntervalSince1970), .text(snapshot)]
        try db.transaction {
            if value.revision == 0 {
                try db.execute("INSERT INTO reviewer VALUES (?, ?, ?, ?, ?)", fields)
            } else {
                let match = try db.query("SELECT 1 FROM reviewer WHERE id = ? AND folder_id = ? AND revision = ? AND id NOT IN (SELECT item FROM trash)",
                                         [.init(value.id), .init(value.folderID), .integer(Int64(value.revision))]) { _ in true }
                guard !match.isEmpty else { throw SQLiteStoreError.unavailable }
                try db.execute("INSERT INTO history SELECT id, revision, updated, snapshot FROM reviewer WHERE id = ?",
                               [.init(value.id)])
                try db.execute("UPDATE reviewer SET revision = ?3, updated = ?4, snapshot = ?5 WHERE id = ?1 AND folder_id = ?2", fields)
                try db.execute("DELETE FROM history WHERE reviewer_id = ? AND revision < ?",
                               [.init(value.id), .integer(Int64(next.revision - 20))])
            }
        }
        return next
    }
}

extension ManagedImportService {
    public func presets() throws -> [Preset] {
        try database().query("SELECT snapshot FROM preset ORDER BY rowid DESC") { row in
            let json = SQLiteConnection.text(row, at: 0) ?? ""
            return try JSONDecoder().decode(Preset.self, from: Data(json.utf8))
        }
    }

    public func storePreset(_ preset: Preset) throws {
        let snapshot = String(decoding: try JSONEncoder().encode(preset), as: UTF8.self)
        try database().execute("INSERT INTO preset VALUES (?, ?)", [.init(preset.id), .text(snapshot)])
    }
}

extension ManagedImportService {
    public enum Change: Sendable {
        case rename(String), move(UUID), duplicate, delete, restore
    }

    public func citedSources(for document: Reviewer) throws -> [ManagedSource] {
        let ids = Set(document.blocks.compactMap { $0.citation?.sourceID } + (document.plan?.sources.map(\.sourceID) ?? []))
        return try database().query("SELECT \(Self.columns) FROM source WHERE id NOT IN (SELECT item FROM trash) ORDER BY imported_at",
                                    row: Self.decode).filter { $0.folderID == document.folderID || ids.contains($0.id) }
    }

    // Read the latest snapshot under the same write lock as the entire batch.
    public func change(_ ids: Set<UUID>, in folder: UUID, to action: Change) throws {
        let db = try database()
        try db.transaction {
            guard !ids.isEmpty else { throw SQLiteStoreError.unavailable }
            for id in ids {
                let key: [SQLiteConnection.Value] = [.init(id), .init(folder)]
                let source = try !db.query("SELECT 1 FROM source WHERE id = ? AND folder_id = ?", key) { _ in true }.isEmpty
                var reviewer = try db.query("SELECT snapshot FROM reviewer WHERE id = ? AND folder_id = ?",
                                            key, row: Self.decodeReviewer).first
                guard source != (reviewer != nil) else { throw SQLiteStoreError.unavailable }
                let deleted = try !db.query("SELECT 1 FROM trash WHERE item = ?", [.init(id)]) { _ in true }.isEmpty
                if case .restore = action {
                    guard deleted else { throw SQLiteStoreError.unavailable }
                    try db.execute("DELETE FROM trash WHERE item = ?", [.init(id)])
                    continue
                }
                guard !deleted else { throw SQLiteStoreError.unavailable }
                switch action {
                case .delete:
                    try db.execute("INSERT INTO trash VALUES (?, ?)", [.init(id), .real(Date().timeIntervalSince1970)])
                    continue
                case .restore: continue
                case .rename(let raw):
                    let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard ids.count == 1, (1...240).contains(name.count), !name.contains("/"),
                          name.rangeOfCharacter(from: .controlCharacters) == nil else { throw SQLiteStoreError.unavailable }
                    if source {
                        try db.execute("UPDATE source SET original_name = ? WHERE id = ?", [.text(name), .init(id)])
                    }
                    reviewer?.title = name
                case .move(let target):
                    try requireFolder(target, db: db)
                    if source {
                        try db.execute("UPDATE source SET folder_id = ? WHERE id = ?", [.init(target), .init(id)])
                    }
                    reviewer?.folderID = target
                case .duplicate:
                    guard let original = reviewer else { throw SQLiteStoreError.unavailable }
                    reviewer = original.duplicate()
                }
                guard var value = reviewer else { continue }
                let inserting = value.revision == 0
                value.revision += 1
                let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                let fields: [SQLiteConnection.Value] = [.init(value.id), .init(value.folderID), .integer(Int64(value.revision)),
                                                        .real(Date().timeIntervalSince1970), .text(json)]
                if inserting {
                    try db.execute("INSERT INTO reviewer VALUES (?, ?, ?, ?, ?)", fields)
                } else {
                    try db.execute("UPDATE reviewer SET folder_id = ?2, revision = ?3, updated = ?4, snapshot = ?5 WHERE id = ?1", fields)
                }
            }
        }
    }
}
