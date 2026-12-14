import Foundation
import SpecsCore
import SpecsStorage
import Testing

struct SQLiteFolderRepositoryTests {
    @Test func changesAndStableOrderSurviveReopen() async throws {
        try await withLibrary { directory in
            let repository = SQLiteFolderRepository(libraryDirectory: directory)
            let first = try await repository.createFolder(named: " First ", in: nil)
            let second = try await repository.createFolder(named: "Second", in: nil)
            let child = try await repository.createFolder(named: "Child", in: first.id)
            try await repository.renameFolder(first.id, to: "Renamed")
            try await repository.moveFolder(child.id, to: second.id)

            let reopened = SQLiteFolderRepository(libraryDirectory: directory)
            let rows = try await reopened.folders()
            #expect(rows.map(\.id) == [first.id, second.id, child.id])
            #expect(rows.map(\.name) == ["Renamed", "Second", "Child"])
            #expect(rows.last?.parentID == second.id)
        }
    }

    @Test func invalidMutationsLeaveExistingRowsIntact() async throws {
        try await withLibrary { directory in
            let repository = SQLiteFolderRepository(libraryDirectory: directory)
            let parent = try await repository.createFolder(named: "Parent", in: nil)
            let child = try await repository.createFolder(named: "Child", in: parent.id)
            await #expect(throws: LibraryFolderError.cycle) { try await repository.moveFolder(parent.id, to: child.id) }
            await #expect(throws: LibraryFolderError.cycle) { try await repository.moveFolder(parent.id, to: parent.id) }
            await #expect(throws: LibraryFolderError.missingParent) { try await repository.moveFolder(child.id, to: UUID()) }
            await #expect(throws: LibraryFolderError.missingParent) { _ = try await repository.createFolder(named: "Valid", in: UUID()) }
            await #expect(throws: LibraryFolderError.invalidName) { try await repository.renameFolder(parent.id, to: "  ") }
            await #expect(throws: LibraryFolderError.invalidName) { try await repository.renameFolder(child.id, to: "A/B") }
            await #expect(throws: LibraryFolderError.notEmpty) { _ = try await repository.removeEmptyFolder(parent.id) }
            #expect(try await repository.folders() == [parent, child])
        }
    }

    @Test func deletionSurvivesReopenAndRecoveryPreservesIdentityAndOrder() async throws {
        try await withLibrary { directory in
            let repository = SQLiteFolderRepository(libraryDirectory: directory)
            let folder = try await repository.createFolder(named: "Recoverable", in: nil)
            let other = try await repository.createFolder(named: "Other", in: nil)
            let deleted = try await repository.removeEmptyFolder(folder.id)
            let reopened = SQLiteFolderRepository(libraryDirectory: directory)
            #expect(try await reopened.folders() == [other])
            try await reopened.restoreFolder(deleted)
            await #expect(throws: LibraryFolderError.alreadyExists) { try await reopened.restoreFolder(deleted) }
            #expect(try await reopened.folders() == [folder, other])
        }
    }

    @Test func unavailableStoreCanRecoverWithoutReplacingExistingData() async throws {
        try await withLibrary { directory in
            let blocker = directory.appending(path: "DB")
            try Data("Keep this file".utf8).write(to: blocker)
            let repository = SQLiteFolderRepository(libraryDirectory: directory)
            await #expect(throws: LibraryFolderError.storageUnavailable) { _ = try await repository.folders() }
            #expect(try String(contentsOf: blocker, encoding: .utf8) == "Keep this file")
            try FileManager.default.removeItem(at: blocker)
            #expect(try await repository.folders().isEmpty)
        }
    }

    private func withLibrary(_ run: (URL) async throws -> Void) async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "specs-folders-\(UUID().uuidString)")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        try await run(directory)
    }
}
