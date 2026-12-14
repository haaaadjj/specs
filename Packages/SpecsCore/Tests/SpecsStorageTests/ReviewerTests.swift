import Foundation
import SpecsCore
import SpecsStorage
import Testing

struct ReviewerTests {
    @Test func crossBlockEditAndRevisionRecovery() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SQLiteFolderRepository(libraryDirectory: root)
        let folder = try await folders.createFolder(named: "Practice", in: nil)
        let service = ManagedImportService(libraryDirectory: root)
        let initial = Reviewer(folderID: folder.id, blocks: [Block(.heading, text: "🧪ABC"), Block(.text, text: "XYZ"), Block(.code, text: "let x")])
        let saved = try await service.save(initial)
        var changed = saved
        changed.replace(NSRange(location: 2, length: 5), with: "new\nline")
        #expect(changed.text == "🧪new\nlineYZ\nlet x")
        #expect(changed.blocks.map(\.id) == initial.blocks.map(\.id))
        let next = try await service.save(changed)
        await #expect(throws: (any Error).self) { _ = try await service.save(saved) }
        let reopened = ManagedImportService(libraryDirectory: root)
        #expect(try await reopened.reviewers(in: folder.id) == [next])
        #expect(try await reopened.history(for: next.id) == [saved])
        await #expect(throws: LibraryFolderError.notEmpty) { _ = try await folders.removeEmptyFolder(folder.id) }
    }
}
