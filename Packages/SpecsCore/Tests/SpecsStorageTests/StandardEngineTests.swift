import CoreGraphics
import CoreText
import Foundation
import SpecsCore
import SpecsStorage
import Testing

struct StandardEngineTests {
    @Test func mixedReviewRespectsRangesAndSurvivesEditing() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try await SQLiteFolderRepository(libraryDirectory: root).createFolder(named: "Science", in: nil)
        let store = ManagedImportService(libraryDirectory: root)
        var readings: [UUID: Reading] = [:]
        var selections: [SelectionSnapshot] = []
        for (name, text) in [("lecture.txt", "Excluded\nMass is a property. Mass can be measured.\nExample: ice."),
                             ("lab.md", "Excluded\n# Matter\n- Record mass\n- Compare samples")] {
            let url = root.appending(path: name)
            try Data(text.utf8).write(to: url)
            guard case .imported(let source) = try await store.importFile(url, into: folder.id)
            else { Issue.record("Expected import"); return }
            let reading = try await store.reading(source)
            readings[source.id] = reading
            selections.append(SelectionSnapshot(source: source, segments: Array(reading.segments.dropFirst())))
        }
        let pdf = root.appending(path: "lab.pdf")
        var box = CGRect(x: 0, y: 0, width: 360, height: 180)
        let context = try #require(CGContext(pdf as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 20, y: 90)
        let line = NSAttributedString(string: "Volume is space occupied.", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        ])
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
        context.endPDFPage()
        context.closePDF()
        guard case .imported(let digital) = try await store.importFile(pdf, into: folder.id)
        else { Issue.record("Expected digital PDF"); return }
        let pages = try await store.reading(digital)
        #expect(pages.segments.first?.text.contains("Volume") == true)
        readings[digital.id] = pages
        selections.append(SelectionSnapshot(source: digital, segments: pages.segments))
        let engine = StandardEngine()
        var preset = Preset()
        preset.sections = [.concepts]
        preset.coverage = .focused
        preset.detail = .concise
        let focused = try await engine.generate(GenerationPlan(preset: preset, sources: selections), readings: readings) { _ in }
        preset.coverage = .comprehensive
        let broad = try await engine.generate(GenerationPlan(preset: preset, sources: selections), readings: readings) { _ in }
        #expect(focused.blocks.count < broad.blocks.count)
        preset.detail = .detailed
        let plan = GenerationPlan(preset: preset, sources: selections)
        let detailed = try await engine.generate(plan, readings: readings) { _ in }
        #expect(broad.blocks.count == detailed.blocks.count)
        #expect(!broad.blocks.contains { $0.text.contains("measured") })
        #expect(detailed.blocks.contains { $0.text.contains("measured") })
        #expect(!detailed.blocks.contains { $0.text.contains("Excluded") })
        let refs = detailed.blocks.compactMap(\.citation)
        #expect(refs.count == 6)
        for ref in refs {
            let reading = try #require(readings[ref.sourceID])
            #expect(ref.resolve(in: reading) != nil)
        }
        await #expect(throws: GenerationFailure.stale) {
            _ = try await engine.generate(plan, readings: [:]) { _ in }
        }
        preset.sections = [.definitions, .lists, .examples, .questions]
        let structured = GenerationPlan(preset: preset, sources: selections)
        let partial = try await Task { [readings] in
            try await engine.generate(structured, readings: readings) { value in
                if value > 0.2 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }.value
        #expect(partial.partial)
        #expect(!partial.blocks.isEmpty)
        let full = try await engine.generate(structured, readings: readings) { _ in }
        #expect(full.blocks.compactMap(\.section) == preset.sections)
        #expect(!full.partial)
        try await store.storePreset(preset)
        var document = Reviewer(folderID: folder.id, blocks: detailed.blocks)
        document.plan = plan
        document = try await store.save(document)
        document.replace(NSRange(location: 0, length: 0), with: "Edited ")
        let saved = try await store.save(document)
        let reopened = ManagedImportService(libraryDirectory: root)
        #expect(try await reopened.presets() == [preset])
        #expect(try await reopened.reviewers(in: folder.id) == [saved])
        #expect(try await reopened.history(for: saved.id).first?.blocks == detailed.blocks)
    }
}
