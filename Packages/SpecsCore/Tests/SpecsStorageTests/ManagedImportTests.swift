import CoreGraphics
import Foundation
import SpecsCore
@testable import SpecsStorage
import Testing
import ZIPFoundation

struct ManagedImportTests {
    @Test func migratesFolderSchemaAndProtectsAContainerOfManagedOriginals() async throws {
        try await workspace { root, folder in
            let legacy = try SQLiteConnection.library(at: root)
            try legacy.execute("DROP TABLE source")
            try legacy.execute("PRAGMA user_version = 1")
            let service = ManagedImportService(libraryDirectory: root)
            let original = root.appending(path: "sample.txt")
            try Data("Synthetic".utf8).write(to: original)
            _ = try await service.importFile(original, into: folder)
            let folders = SQLiteFolderRepository(libraryDirectory: root)
            #expect(try await folders.folders().first?.id == folder)
            await #expect(throws: LibraryFolderError.notEmpty) { _ = try await folders.removeEmptyFolder(folder) }
            #expect(try await service.sources(in: folder).count == 1)
        }
    }

    @Test func managedCopySurvivesExternalDeletionAndDuplicateChoicesAreExplicit() async throws {
        try await workspace { root, folder in
            let service = ManagedImportService(libraryDirectory: root)
            let original = root.appending(path: "notes.md")
            let data = Data("Synthetic study notes".utf8)
            try data.write(to: original)
            guard case .imported(let initial) = try await service.importFile(original, into: folder)
            else { Issue.record("Expected first import"); return }
            #expect(try await service.importFile(original, into: folder) == .duplicate(initial))
            #expect(try await service.importFile(original, into: folder, duplicate: .reuse(initial.id)) == .reused(initial))
            guard case .imported(let copy) = try await service.importFile(original, into: folder, duplicate: .importAgain)
            else { Issue.record("Expected second import"); return }
            #expect(initial.id != copy.id)
            #expect(initial.contentHash == copy.contentHash)
            #expect(initial.originalName == "notes.md")
            try FileManager.default.removeItem(at: original)
            let reopened = ManagedImportService(libraryDirectory: root)
            let saved = try await reopened.sources(in: folder)
            #expect(Set(saved.map(\.id)) == [initial.id, copy.id])
            #expect(try Data(contentsOf: managedFile(root, initial.id)) == data)
        }
    }

    @Test func validatesDocumentContainersAndRejectsUnsafeInputs() async throws {
        try await workspace { root, folder in
            let service = ManagedImportService(libraryDirectory: root)
            let pdf = root.appending(path: "digital.pdf")
            var rect = CGRect(x: 0, y: 0, width: 100, height: 100)
            let context = try #require(CGContext(pdf as CFURL, mediaBox: &rect, nil))
            context.beginPDFPage(nil)
            context.endPDFPage()
            context.closePDF()
            _ = try await service.importFile(pdf, into: folder)
            for suffix in ["docx", "pptx"] {
                let url = root.appending(path: "sample.\(suffix)")
                try office(url, pptx: suffix == "pptx")
                _ = try await service.importFile(url, into: folder)
            }
            let text = root.appending(path: "sample.txt")
            try Data("Synthetic text".utf8).write(to: text)
            _ = try await service.importFile(text, into: folder)
            let invalid = root.appending(path: "broken.docx")
            try Data("PK".utf8).write(to: invalid)
            await #expect(throws: ManagedImportError.malformedDocument) { _ = try await service.importFile(invalid, into: folder) }
            let unsafe = root.appending(path: "unsafe.docx")
            try office(unsafe, pptx: false, extra: "../outside")
            await #expect(throws: ManagedImportError.unsafeArchive) { _ = try await service.importFile(unsafe, into: folder) }
            let linked = root.appending(path: "linked.txt")
            try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: text)
            await #expect(throws: ManagedImportError.invalidSource) { _ = try await service.importFile(linked, into: folder) }
            let unsupported = root.appending(path: "original.exe")
            await #expect(throws: ManagedImportError.unsupportedType) { _ = try await service.importFile(unsupported, into: folder) }
            #expect(try await service.sources(in: folder).count == 4)
        }
    }

    @Test func enforcesInputAndExpansionLimits() async throws {
        try await workspace { root, folder in
            let service = ManagedImportService(libraryDirectory: root,
                                               limits: ImportLimits(fileBytes: 8_192, textBytes: 32, expandedBytes: 1_024))
            let text = root.appending(path: "large.txt")
            try Data(repeating: 65, count: 33).write(to: text)
            await #expect(throws: ManagedImportError.inputTooLarge) { _ = try await service.importFile(text, into: folder) }
            let zip = root.appending(path: "expansion.docx")
            try office(zip, pptx: false, extra: "padding", size: 2_048)
            await #expect(throws: ManagedImportError.archiveTooLarge) { _ = try await service.importFile(zip, into: folder) }
            #expect(try await service.sources(in: folder).isEmpty)
        }
    }

    @Test func failureAndCancellationLeaveNoReadyRow() async throws {
        try await workspace { root, folder in
            let text = root.appending(path: "sample.txt")
            try Data("Synthetic".utf8).write(to: text)
            enum Injected: Error { case failure }
            for point in [ManagedImportService.Checkpoint.beforePromotion, .afterPromotion] {
                let service = ManagedImportService(libraryDirectory: root) { current in
                    if current == point { throw Injected.failure }
                }
                await #expect(throws: ManagedImportError.storageUnavailable) { _ = try await service.importFile(text, into: folder) }
                #expect(try await service.sources(in: folder).isEmpty)
            }
            let cancelled = ManagedImportService(libraryDirectory: root) { current in
                if current == .afterPromotion { withUnsafeCurrentTask { $0?.cancel() } }
            }
            let task = Task { try await cancelled.importFile(text, into: folder) }
            await #expect(throws: CancellationError.self) { _ = try await task.value }
            #expect(try await cancelled.sources(in: folder).isEmpty)
            for area in ["Staging", "Sources"] {
                #expect(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: area).path).isEmpty)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Recovery").path).count == 1)
        }
    }

    @Test func reopeningQuarantinesOrphansAndPreservesMissingMetadata() async throws {
        try await workspace { root, folder in
            let initial = ManagedImportService(libraryDirectory: root)
            let text = root.appending(path: "sample.txt")
            try Data("Synthetic".utf8).write(to: text)
            guard case .imported(let saved) = try await initial.importFile(text, into: folder)
            else { Issue.record("Expected managed source"); return }
            try FileManager.default.removeItem(at: managedFile(root, saved.id))
            for area in ["Sources", "Staging"] {
                let orphan = root.appending(path: area).appending(path: UUID().uuidString)
                try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: false)
                try Data("Orphan".utf8).write(to: orphan.appending(path: "original"))
            }
            let restarted = ManagedImportService(libraryDirectory: root)
            let recovery = try await restarted.reconcile()
            #expect(recovery.quarantinedCopies == 2)
            #expect(recovery.missingOriginals == 1)
            let source = try #require(try await restarted.sources(in: folder).first)
            #expect(source.id == saved.id)
            #expect(source.availability == .missing)
            #expect(try await restarted.reconcile().quarantinedCopies == 0)
        }
    }

    private func workspace(_ run: (URL, UUID) async throws -> Void) async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "specs-import-\(UUID())")
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let folder = UUID()
        let db = try SQLiteConnection.library(at: root)
        // Insert a real foreign-key parent without depending on the folder UI.
        try db.execute("INSERT INTO folder VALUES (?, NULL, 'Synthetic', 1, 0, 0)", [.init(folder)])
        try await run(root, folder)
    }

    private func managedFile(_ root: URL, _ id: UUID) -> URL {
        root.appending(path: "Sources").appending(path: id.uuidString).appending(path: "original")
    }

    private func office(_ url: URL, pptx: Bool, extra: String? = nil, size: Int = 32) throws {
        let archive = try Archive(url: url, accessMode: .create)
        let main = pptx ? "ppt/presentation.xml" : "word/document.xml"
        let root = pptx ? "presentation" : "document"
        let ns = pptx ? "presentationml" : "wordprocessingml"
        let kind = pptx ? "presentation" : "document"
        let parts = [
            "[Content_Types].xml": """
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
              <Override PartName="/\(main)" ContentType="application/vnd.openxmlformats-officedocument.\(ns).\(kind).main+xml"/>
            </Types>
            """,
            "_rels/.rels": """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
              <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"
                            Target="\(main)"/>
            </Relationships>
            """,
            main: "<\(root) xmlns=\"http://schemas.openxmlformats.org/\(ns)/2006/main\"/>"
        ]
        for (name, text) in parts { try entry(name, Data(text.utf8), in: archive) }
        if let extra { try entry(extra, Data(repeating: 65, count: size), in: archive) }
    }

    private func entry(_ path: String, _ data: Data, in archive: Archive) throws {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                             compressionMethod: .deflate) { position, count in
            let offset = Int(position)
            return data.subdata(in: offset..<(offset + count))
        }
    }
}
