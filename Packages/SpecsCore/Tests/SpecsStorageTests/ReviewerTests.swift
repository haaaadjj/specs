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

extension ReviewerTests {
    @Test func libraryBatchPreservesManagedCopiesAndReferences() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SQLiteFolderRepository(libraryDirectory: root)
        let a = try await folders.createFolder(named: "A", in: nil)
        let b = try await folders.createFolder(named: "B", in: nil)
        let store = ManagedImportService(libraryDirectory: root)
        let url = root.appending(path: "example.txt")
        try Data("An excerpt".utf8).write(to: url)
        guard case .imported(let source) = try await store.importFile(url, into: a.id)
        else { Issue.record("Expected import"); return }
        let reading = try await store.reading(source)
        let ref = Citation(try #require(reading.segments.first), excerpt: "An excerpt")
        let draft = try await store.save(Reviewer(folderID: a.id, blocks: [Block(.reference, citation: ref)]))
        try await store.change([source.id], in: a.id, to: .rename("Reading"))
        try await store.change([draft.id], in: a.id, to: .duplicate)
        try await store.change([draft.id], in: a.id, to: .move(b.id))
        let moved = try await store.reviewers(in: b.id)
        let item = try #require(moved.first)
        #expect(item.id == draft.id && item.folderID == b.id)
        #expect(try await store.citedSources(for: item).first?.originalName == "Reading")
        let copies = try await store.reviewers(in: a.id)
        #expect(copies.first?.blocks.first?.id != draft.blocks.first?.id)
        #expect(copies.first?.blocks.first?.citation == ref)
        await #expect(throws: (any Error).self) {
            try await store.change([source.id, UUID()], in: a.id, to: .delete)
        }
        #expect(try await store.sources(in: a.id).count == 1)
        try await store.change([source.id], in: a.id, to: .delete)
        #expect(try await store.citedSources(for: item).isEmpty)
        let reopened = ManagedImportService(libraryDirectory: root)
        try await reopened.change([source.id], in: a.id, to: .restore)
        let restored = try await reopened.reading(source)
        #expect(ref.resolve(in: restored) == reading.segments.first)
    }
}
