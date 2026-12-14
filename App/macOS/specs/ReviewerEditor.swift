import AppKit
import SpecsCore
import SpecsStorage
import SwiftUI

struct ReviewerShelf: View {
    let folder: LibraryFolder
    let service: ManagedImportService
    @State private var studio = false
    @State private var generated: Reviewer?
    @State private var items: [Reviewer] = []
    @State private var opened: Reviewer?
    @State private var query = ""
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Reviewers · \(folder.name)").font(.headline)
                Spacer()
                Button("Reviewer Studio") { studio = true }
                Button("New Reviewer") { opened = Reviewer(folderID: folder.id) }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField("Search reviewer titles and text", text: $query)
            if let errorMessage { Text(errorMessage) }
            List(items.filter { query.isEmpty || $0.title.localizedStandardContains(query) ||
                $0.text.localizedStandardContains(query) }) { item in
                Button { opened = item } label: {
                    VStack(alignment: .leading) {
                        Text(item.title).font(.headline)
                        Text(item.text).lineLimit(2).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .frame(minWidth: 640, minHeight: 400).padding()
        .task { await refresh() }
        .sheet(isPresented: $studio, onDismiss: {
            opened = generated
            generated = nil
        }) {
            ReviewerStudio(folder: folder, service: service) { generated = $0 }
        }
        .sheet(item: $opened, onDismiss: { Task { await refresh() } }) { reviewer in
            ReviewerEditor(session: EditorSession(reviewer, service: service))
        }
    }

    private func refresh() async {
        do { items = try await service.reviewers(in: folder.id); errorMessage = nil }
        catch { errorMessage = "Unable to read saved reviewers." }
    }
}

@MainActor @Observable
final class EditorSession {
    let service: ManagedImportService
    let undo = UndoManager()
    var document: Reviewer
    var index = 0
    var selection: NSRange?
    var dirty = false
    var saving = false
    var failed = false
    var sources: [ManagedSource] = []
    var readings: [UUID: Reading] = [:]
    private var timer: Task<Void, Never>?

    init(_ document: Reviewer, service: ManagedImportService) {
        self.document = document
        self.service = service
        undo.levelsOfUndo = 100
    }

    var current: Block { document.blocks[index] }

    func apply(_ blocks: [Block], at position: Int, moveCaret: Bool = true) {
        let previous = document.blocks
        let old = index
        undo.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.apply(previous, at: old) }
        }
        document.blocks = blocks.isEmpty ? [Block()] : blocks
        index = min(max(0, position), document.blocks.count - 1)
        if moveCaret { selection = NSRange(location: document.location(index) + current.text.utf16.count, length: 0) }
        changed()
    }

    func insert(_ kind: Block.Kind, citation: Citation? = nil) {
        var blocks = document.blocks
        let block = Block(kind, text: citation?.excerpt, citation: citation)
        if current.text.isEmpty && current.citation == nil {
            blocks[index] = block
            apply(blocks, at: index)
        } else {
            blocks.insert(block, at: index + 1)
            apply(blocks, at: index + 1)
        }
    }

    func changed() {
        dirty = true
        timer?.cancel()
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            await self?.flush()
        }
    }

    func flush() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        while dirty {
            let snapshot = document
            do {
                let saved = try await service.save(snapshot)
                dirty = document != snapshot
                document.revision = saved.revision
                failed = false
            } catch { failed = true; return }
        }
    }

    func loadSources() async {
        do {
            sources = try await service.sources(in: document.folderID)
            for source in sources {
                if Task.isCancelled { return }
                readings[source.id] = try? await service.reading(source)
            }
        } catch { sources = [] }
    }
}

struct ReviewerEditor: View {
    @State var session: EditorSession
    @State private var regeneration: Replacement?
    @State private var regenerating = false
    @State private var reference: ManagedSource?
    @State private var history: [Reviewer] = []
    @State private var restore: Reviewer?
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField("Reviewer title", text: Binding(get: { session.document.title }, set: {
                    session.document.title = $0
                    session.changed()
                })).font(.title2)
                if session.failed {
                    Button("Save failed · Retry") { Task { await session.flush() } }
                } else {
                    Text(session.dirty || session.saving ? "Saving…" : session.document.revision == 0 ? "New" : "Saved")
                }
                Menu("History") {
                    ForEach(history, id: \.revision) { version in
                        Button("Restore revision \(version.revision)") { restore = version }
                    }
                    Button("Refresh Versions") { Task { await versions() } }
                }
                Button("Done") {
                    Task {
                        await session.flush()
                        if !session.dirty { dismiss() }
                    }
                }.disabled(session.saving)
            }
            controls
            if session.document.plan != nil {
                HStack {
                    if let report = session.document.report {
                        Menu("Original Coverage") {
                            ForEach(report.indices, id: \.self) { i in Text(report[i]) }
                        }
                    }
                    Button("Regenerate Section…") { regenerate() }
                        .disabled(regenerating || sectionStart == nil)
                    if regenerating { ProgressView().controlSize(.small) }
                }
            }
            Divider()
            BlockText(session: session)
            Divider()
            if let errorMessage { Text(errorMessage) }
            if let citation = session.current.citation {
                if let source = session.sources.first(where: { $0.id == citation.sourceID }),
                   let reading = session.readings[source.id], citation.resolve(in: reading) != nil {
                    Button("\(source.originalName) · \(citation.locator)") { reference = source }
                    if session.current.edited { Text("Edited since extraction. Verify against the source.") }
                } else {
                    Text("Missing or unresolved reference · \(citation.locator)")
                }
            } else {
                Text("Type / at the start of a block to insert. Use tabs for table columns.").foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 800, minHeight: 500).padding()
        .interactiveDismissDisabled(session.dirty || session.saving)
        .task { await versions(); await session.loadSources() }
        .sheet(item: $regeneration) { proposal in
            VStack(alignment: .leading) {
                Text("Replace this entire section, including your edits?").font(.headline)
                HStack {
                    ScrollView { Text(proposal.original.map(\.text).joined(separator: "\n")) }
                    Divider()
                    ScrollView { Text(proposal.new.map(\.text).joined(separator: "\n")) }
                }
                HStack {
                    Button("Cancel") { regeneration = nil }.keyboardShortcut(.cancelAction)
                    Button("Replace Section", role: .destructive) {
                        var blocks = session.document.blocks
                        guard proposal.range.upperBound <= blocks.count,
                              Array(blocks[proposal.range]) == proposal.original else {
                            errorMessage = "This section changed. Generate a new preview."
                            regeneration = nil
                            return
                        }
                        blocks.replaceSubrange(proposal.range, with: proposal.new)
                        session.apply(blocks, at: proposal.range.lowerBound)
                        regeneration = nil
                    }
                }
            }.padding().frame(width: 680, height: 440)
        }
        .sheet(item: $reference) { source in
            if let reading = session.readings[source.id] {
                SourceReader(source: source, reading: reading, service: session.service,
                             selected: session.current.citation?.segmentID)
            }
        }
        .confirmationDialog("Replace with this saved revision?", isPresented: Binding(
            get: { restore != nil }, set: { if !$0 { restore = nil } }), presenting: restore) { old in
            Button("Restore", role: .destructive) {
                session.document.title = old.title
                session.apply(old.blocks, at: 0)
            }
        }
    }

    private struct Replacement: Identifiable {
        let id = UUID()
        let range: Range<Int>
        let original: [Block]
        let new: [Block]
    }

    private var sectionStart: Int? {
        session.document.blocks[...session.index].lastIndex { $0.section != nil }
    }

    private func regenerate() {
        let blocks = session.document.blocks
        guard let start = sectionStart, let section = blocks[start].section,
              let plan = session.document.plan else { return }
        let end = blocks[(start + 1)...].firstIndex { $0.section != nil } ?? blocks.count
        regenerating = true
        errorMessage = nil
        Task {
            defer { regenerating = false }
            do {
                let result = try await StandardEngine().generate(plan, readings: session.readings) { _ in }
                guard let first = result.blocks.firstIndex(where: { $0.section == section }), !result.partial else {
                    errorMessage = "No complete replacement available."
                    return
                }
                let last = result.blocks[(first + 1)...].firstIndex { $0.section != nil } ?? result.blocks.count
                regeneration = Replacement(range: start..<end, original: Array(blocks[start..<end]), new: Array(result.blocks[first..<last]))
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func versions() async {
        do { history = try await session.service.history(for: session.document.id) }
        catch { errorMessage = "Could not load revision history." }
    }

    private var controls: some View {
        HStack {
            Menu("Insert") {
                ForEach(Block.Kind.allCases, id: \.self) { kind in
                    Button(kind.rawValue.capitalized) { session.insert(kind) }
                }
            }
            Menu(session.current.kind.rawValue.capitalized) {
                ForEach(Block.Kind.allCases, id: \.self) { kind in
                    Button("Convert to \(kind.rawValue)") {
                        var blocks = session.document.blocks
                        blocks[session.index].kind = kind
                        if session.current.text.isEmpty { blocks[session.index].text = kind.initial }
                        session.apply(blocks, at: session.index)
                    }
                }
            }
            Menu("Cite") {
                ForEach(session.sources) { source in
                    Menu(source.originalName) {
                        ForEach(session.readings[source.id]?.segments ?? []) { segment in
                            if !segment.text.isEmpty {
                                Button("\(segment.locator) · \(segment.text.prefix(28))") {
                                    let excerpt = String(segment.text.prefix(240))
                                    session.insert(.reference, citation: Citation(segment, excerpt: excerpt))
                                }
                            }
                        }
                    }
                }
            }
            Button("Up") { move(-1) }.disabled(session.index == 0)
            Button("Down") { move(1) }.disabled(session.index + 1 == session.document.blocks.count)
            Button("Delete") {
                var blocks = session.document.blocks
                blocks.remove(at: session.index)
                session.apply(blocks, at: session.index)
            }
            Spacer()
            Button("Undo") { session.undo.undo() }.keyboardShortcut("z")
            Button("Redo") { session.undo.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }

    private func move(_ delta: Int) {
        var blocks = session.document.blocks
        blocks.swapAt(session.index, session.index + delta)
        session.apply(blocks, at: session.index + delta)
    }
}

private struct BlockText: NSViewRepresentable {
    let session: EditorSession
    func makeCoordinator() -> Coordinator { Coordinator(session) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        let view = NSTextView(usingTextLayoutManager: true)
        view.isRichText = false
        view.allowsUndo = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width: 18, height: 14)
        view.delegate = context.coordinator
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, !view.hasMarkedText() else { return }
        let coordinator = context.coordinator
        let blocks = session.document.blocks
        guard coordinator.rendered != blocks || session.selection != nil else { return }
        coordinator.updating = true
        defer { coordinator.updating = false }
        coordinator.rendered = blocks
        let text = session.document.text
        if view.string != text { view.string = text }
        var start = 0
        for block in blocks {
            let range = NSRange(location: start, length: block.text.utf16.count)
            let font: NSFont
            switch block.kind {
            case .heading: font = .preferredFont(forTextStyle: .title2)
            case .code, .table: font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            case .callout: font = .boldSystemFont(ofSize: NSFont.systemFontSize)
            default: font = .preferredFont(forTextStyle: .body)
            }
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 8
            if [.list, .callout, .reference].contains(block.kind) { style.firstLineHeadIndent = 18; style.headIndent = 18 }
            if block.kind == .table { style.tabStops = []; style.defaultTabInterval = 160 }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: style
            ]
            view.textStorage?.setAttributes(attributes, range: range)
            if block.id == session.current.id { view.typingAttributes = attributes }
            start += range.length + 1
        }
        if let range = session.selection {
            view.setSelectedRange(range)
            view.scrollRangeToVisible(range)
            DispatchQueue.main.async { if session.selection == range { session.selection = nil } }
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        let session: EditorSession
        var updating = false
        var rendered: [Block] = []
        var pending: (NSRange, String)?
        init(_ session: EditorSession) { self.session = session }

        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            if replacementString == "/", range.length == 0, !view.hasMarkedText(),
               range.location == session.document.location(session.index) {
                let menu = NSMenu()
                for kind in Block.Kind.allCases {
                    let item = menu.addItem(withTitle: kind.rawValue.capitalized, action: #selector(insertBlock(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = kind.rawValue
                }
                let rect = view.firstRect(forCharacterRange: range, actualRange: nil)
                menu.popUp(positioning: nil, at: rect.origin, in: nil)
                return false
            }
            pending = replacementString.map { (range, $0) }
            return true
        }

        @objc private func insertBlock(_ item: NSMenuItem) {
            if let name = item.representedObject as? String, let kind = Block.Kind(rawValue: name) {
                session.insert(kind)
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !updating, let view = notification.object as? NSTextView, !view.hasMarkedText(),
                  view.string == session.document.text else { return }
            session.index = session.document.index(at: view.selectedRange().location)
        }

        func textDidChange(_ notification: Notification) {
            guard !updating, let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            var document = session.document
            let old = document.text as NSString
            let new = view.string
            defer { pending = nil }
            guard new != old as String else { return }
            if let (range, replacement) = pending, NSMaxRange(range) <= old.length,
               old.replacingCharacters(in: range, with: replacement) == new {
                document.replace(range, with: replacement)
            } else {
                // Composition and multi-range edits can arrive as a single committed change.
                let before = old as String
                let start = zip(before, new).prefix { $0.0 == $0.1 }.count
                let end = zip(before.dropFirst(start).reversed(), new.dropFirst(start).reversed())
                    .prefix { $0.0 == $0.1 }.count
                let range = NSRange(location: before.prefix(start).utf16.count,
                                    length: before.dropFirst(start).dropLast(end).utf16.count)
                document.replace(range, with: String(new.dropFirst(start).dropLast(end)))
            }
            session.apply(document.blocks, at: document.index(at: view.selectedRange().location), moveCaret: false)
        }
    }
}
