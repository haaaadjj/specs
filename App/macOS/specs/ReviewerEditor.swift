import AppKit
import SpecsCore
import SpecsStorage
import SwiftUI

@MainActor @Observable
final class EditorSession {
    let service: ManagedImportService
    let undo = UndoManager()
    var document: Reviewer
    var index = 0
    var selection: NSRange?
    var dirty = false
    var saving = false
    var generating = false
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
            sources = try await service.citedSources(for: document)
            for source in sources {
                if Task.isCancelled { return }
                readings[source.id] = try? await service.reading(source)
            }
        } catch { sources = [] }
    }
}

struct ReviewerEditor: View {
    let session: EditorSession
    let folderName: String
    let back: () -> Void
    @State private var regeneration: Replacement?
    @State private var request: ModelRequest?
    @State private var generation: Task<Void, Never>?
    private var regenerating: Bool { session.generating }
    @State private var reference: ManagedSource?
    @State private var history: [Reviewer] = []
    @State private var restore: Reviewer?
    @State private var errorMessage: String?
    var body: some View {
        Group {
            if let source = reference, let reading = session.readings[source.id] {
                SourceReader(source: source, reading: reading, service: session.service,
                             selected: session.current.citation?.segmentID, backTitle: "Reviewer") {
                    jump(to: session.index)
                    reference = nil
                }
            } else if let request {
                TransmissionReview(request: request, cancel: { self.request = nil }) {
                    self.request = nil
                    regenerate(authorization: request)
                }
            } else if let regeneration {
                comparison(regeneration)
            } else {
                document
            }
        }
        .task { await versions(); await session.loadSources() }
        .confirmationDialog("Replace with this saved revision?", isPresented: Binding(
            get: { restore != nil }, set: { if !$0 { restore = nil } }), presenting: restore) { old in
            Button("Restore", role: .destructive) {
                session.document.title = old.title
                session.apply(old.blocks, at: 0)
            }
        }
    }

    private var document: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button(folderName, systemImage: "chevron.left") {
                    Task {
                        await session.flush()
                        if !session.dirty && !session.saving { back() }
                    }
                }.lineLimit(1).disabled(session.saving || regenerating)
                Spacer()
                if session.document.blocks.contains(where: { $0.kind == .heading }) {
                    Menu("Contents") {
                        ForEach(session.document.blocks.filter { $0.kind == .heading }) { heading in
                            Button(heading.text.isEmpty ? "Untitled heading" : heading.text) {
                                if let index = session.document.blocks.firstIndex(where: { $0.id == heading.id }) {
                                    jump(to: index)
                                }
                            }
                        }
                    }.fixedSize()
                }
                Button("Undo", systemImage: "arrow.uturn.backward") { session.undo.undo() }
                    .labelStyle(.iconOnly).keyboardShortcut("z").help("Undo")
                Button("Redo", systemImage: "arrow.uturn.forward") { session.undo.redo() }
                    .labelStyle(.iconOnly).keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo")
                options
            }.buttonStyle(.borderless).padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                TextField("Reviewer title", text: Binding(get: { session.document.title }, set: {
                    session.document.title = $0
                    session.changed()
                }), axis: .vertical)
                    .textFieldStyle(.plain).font(.largeTitle.bold()).lineLimit(1...3)
                if let plan = session.document.plan {
                    Text("\(plan.preset.name) · \(plan.sources.count) \(plan.sources.count == 1 ? "source" : "sources")")
                        .foregroundStyle(.secondary)
                }
                Divider()
                BlockText(session: session)
            }.padding(.horizontal, 32).padding(.top, 24).frame(maxWidth: 800)
            Divider()
            footer
        }.background(Color(nsColor: .textBackgroundColor))
    }

    private var options: some View {
        Menu("Reviewer Options", systemImage: "ellipsis.circle") {
            Menu("History") {
                ForEach(history, id: \.revision) { version in
                    Button("Restore revision \(version.revision)") { restore = version }
                }
                Button("Refresh Versions") { Task { await versions() } }
            }
            if let report = session.document.report {
                Menu("Original Coverage") {
                    ForEach(report.indices, id: \.self) { i in Text(report[i]) }
                }
            }
        }.labelStyle(.iconOnly).menuIndicator(.hidden).fixedSize().help("History and coverage")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let errorMessage { Text(errorMessage) }
            HStack {
                controls
                if regenerating {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { generation?.cancel() }
                }
                Spacer()
                if session.failed {
                    Button("Save failed · Retry") { Task { await session.flush() } }
                } else {
                    Text(session.dirty || session.saving ? "Saving…" : session.document.revision == 0 ? "New" : "Saved locally")
                        .foregroundStyle(.secondary)
                }
            }
            if session.current.supplemental == true {
                Text("Supplemental · Model explanation without source evidence").font(.caption.bold())
            }
            if let citation = session.current.citation {
                if let source = session.sources.first(where: { $0.id == citation.sourceID }),
                   let reading = session.readings[source.id], citation.resolve(in: reading) != nil {
                    Button("\(source.originalName) · \(citation.locator)", systemImage: "link") {
                        reference = source
                    }.buttonStyle(.link).font(.caption).lineLimit(1).disabled(regenerating)
                    if session.current.edited { Text("Edited since extraction. Verify against the source.") }
                } else { Text("Missing or unresolved reference · \(citation.locator)") }
            } else {
                Text(session.current.kind == .table ? "Use tabs for table columns." : "Type / at the start of a block to insert.")
                    .foregroundStyle(.secondary)
            }
        }.font(.callout).padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
    }

    private func jump(to index: Int) {
        session.index = index
        session.selection = NSRange(location: session.document.location(index), length: 0)
    }

    private func comparison(_ proposal: Replacement) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Replace this section, including your edits?").font(.title2.bold())
            HStack(alignment: .top) {
                comparisonColumn("Current", proposal.original)
                Divider()
                comparisonColumn("Proposed", proposal.new)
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
        }.padding(24)
    }

    private func comparisonColumn(_ title: String, _ blocks: [Block]) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.headline)
            ScrollView {
                Text(blocks.map(\.text).joined(separator: "\n"))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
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

    private func regenerate(authorization: ModelRequest? = nil) {
        let blocks = session.document.blocks
        guard let start = sectionStart, let section = blocks[start].section,
              var plan = session.document.plan else { return }
        let end = blocks[(start + 1)...].firstIndex { $0.section != nil } ?? blocks.count
        errorMessage = nil
        if plan.provider != nil {
            plan.preset.sections = [section]
            if authorization == nil {
                do { request = try ModelRequest(plan, readings: session.readings) }
                catch { errorMessage = error.localizedDescription }
                return
            }
        }
        session.generating = true
        generation = Task { [plan] in
            defer { session.generating = false; generation = nil }
            do {
                let result = try await plan.engineForRequest(authorization).generate(plan, readings: session.readings) { _ in }
                try Task.checkCancellation()
                guard let first = result.blocks.firstIndex(where: { $0.section == section }), !result.partial else {
                    errorMessage = "No complete replacement available."
                    return
                }
                let last = result.blocks[(first + 1)...].firstIndex { $0.section != nil } ?? result.blocks.count
                regeneration = Replacement(range: start..<end, original: Array(blocks[start..<end]), new: Array(result.blocks[first..<last]))
            } catch is CancellationError { errorMessage = "Regeneration cancelled." }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func versions() async {
        do { history = try await session.service.history(for: session.document.id) }
        catch { errorMessage = "Could not load revision history." }
    }

    private var controls: some View {
        HStack {
            Menu("Insert", systemImage: "plus") {
                ForEach(Block.Kind.allCases, id: \.self) { kind in
                    Button(kind.rawValue.capitalized) { session.insert(kind) }
                }
            }.fixedSize()
            Menu(session.current.kind.rawValue.capitalized, systemImage: "line.3.horizontal") {
                Menu("Convert to") {
                    ForEach(Block.Kind.allCases, id: \.self) { kind in
                        Button(kind.rawValue.capitalized) {
                            var blocks = session.document.blocks
                            blocks[session.index].kind = kind
                            if session.current.text.isEmpty { blocks[session.index].text = kind.initial }
                            session.apply(blocks, at: session.index)
                        }
                    }
                }
                Button("Move Up") { move(-1) }.disabled(session.index == 0)
                Button("Move Down") { move(1) }.disabled(session.index + 1 == session.document.blocks.count)
                if sectionStart != nil && session.document.plan != nil {
                    Button("Regenerate Section…") { regenerate() }.disabled(regenerating)
                }
                Divider()
                Button("Delete Block", role: .destructive) {
                    var blocks = session.document.blocks
                    blocks.remove(at: session.index)
                    session.apply(blocks, at: session.index)
                }
            }.fixedSize()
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
            }.fixedSize()
        }.menuStyle(.borderlessButton)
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
        view.drawsBackground = false
        scroll.drawsBackground = false
        view.textContainer?.lineFragmentPadding = 0
        view.textContainerInset = NSSize(width: 0, height: 12)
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
        let bodySize = NSFont.preferredFont(forTextStyle: .body).pointSize + 2
        var start = 0
        for block in blocks {
            let range = NSRange(location: start, length: block.text.utf16.count)
            let font: NSFont
            switch block.kind {
            case .heading: font = .systemFont(ofSize: bodySize + 7, weight: .semibold)
            case .code, .table: font = .monospacedSystemFont(ofSize: bodySize, weight: .regular)
            case .callout: font = .boldSystemFont(ofSize: bodySize)
            default: font = .systemFont(ofSize: bodySize)
            }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 4
            style.paragraphSpacing = 10
            if block.kind == .heading { style.paragraphSpacingBefore = 12 }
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
