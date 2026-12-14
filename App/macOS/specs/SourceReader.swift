import PDFKit
import QuickLook
import SpecsCore
import SpecsStorage
import SwiftUI
import UniformTypeIdentifiers

struct LibraryDrag: Codable, Transferable {
    let folder: UUID
    let ids: Set<UUID>

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "app.specs.library-items"))
            .visibility(.ownProcess)
    }
}

@MainActor @Observable
final class WorkspaceNavigation {
    enum Page {
        case folder
        case studio
        case source(ManagedSource, Reading, String)
        case editor(EditorSession)
    }

    var page: Page = .folder
    var studioBusy = false
    var refresh = UUID()

    var atFolder: Bool {
        if case .folder = page { return true }
        return false
    }

    var locked: Bool {
        if case .editor(let session) = page { return session.dirty || session.saving || session.generating }
        return studioBusy
    }
}

struct FolderWorkspace: View {
    let folder: LibraryFolder
    let folders: [LibraryFolder]
    let imports: LibraryImports
    @Bindable var navigation: WorkspaceNavigation
    let chooseFiles: () -> Void
    @State private var query = ""
    @State private var reviewers: [Reviewer] = []
    @State private var reviewerError = false
    @State private var loading = true
    @State private var readings: [UUID: Reading] = [:]
    @State private var errors: [UUID: String] = [:]
    @State private var selection = Set<UUID>()
    @State private var removed: [UUID: String] = [:]
    @State private var renaming: UUID?
    @State private var name = ""
    @State private var deleting = Set<UUID>()
    @State private var failure = false
    @State private var retry = UUID()

    private var sources: [ManagedSource] { imports.catalog[folder.id] ?? [] }

    var body: some View {
        switch navigation.page {
        case .folder:
            overview
                .searchable(text: $query, prompt: "Search sources and reviewers")
                .task(id: navigation.refresh) { selection.removeAll(); await loadReviewers() }
                .task(id: sources.map(\.id) + [retry]) {
                    for source in sources where readings[source.id] == nil && errors[source.id] == nil {
                        do { readings[source.id] = try await imports.service.reading(source) }
                        catch is CancellationError { return }
                        catch { errors[source.id] = error.localizedDescription }
                    }
                }
        case .studio:
            ReviewerStudio(folder: folder, service: imports.service, open: edit,
                           busy: $navigation.studioBusy, back: back)
        case .editor(let session):
            ReviewerEditor(session: session, folderName: folder.name, back: back)
        case .source(let source, let reading, let search):
            SourceReader(source: source, reading: reading, service: imports.service,
                         query: search, backTitle: folder.name, back: back)
        }
    }

    private func edit(_ document: Reviewer) {
        navigation.page = .editor(EditorSession(document, service: imports.service))
    }

    private func back() {
        if case .editor = navigation.page { loading = true }
        navigation.page = .folder
    }

    private func loadReviewers() async {
        defer { loading = false }
        do {
            reviewers = try await imports.service.reviewers(in: folder.id)
            let files = try await imports.service.sources(in: folder.id, deleted: true)
            let drafts = try await imports.service.reviewers(in: folder.id, deleted: true)
            removed = Dictionary(files.map { ($0.id, $0.originalName) } + drafts.map { ($0.id, $0.title) },
                                 uniquingKeysWith: { first, _ in first })
            reviewerError = false
        }
        catch { reviewerError = true }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(folder.name).font(.largeTitle.bold()).lineLimit(2)
            if !loading && !reviewerError && imports.catalog[folder.id] != nil {
                Text("\(sources.count) \(sources.count == 1 ? "source" : "sources") · \(reviewers.count) \(reviewers.count == 1 ? "reviewer" : "reviewers")")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Create Reviewer", systemImage: "plus") { navigation.page = .studio }
                    .buttonStyle(.borderedProminent)
                Button("Import", systemImage: "square.and.arrow.down", action: chooseFiles)
                    .keyboardShortcut("i", modifiers: .command)
                Spacer()
                if !removed.isEmpty {
                    Menu("Recently Deleted", systemImage: "trash") {
                        ForEach(removed.keys.sorted(by: { $0.uuidString < $1.uuidString }), id: \.self) { id in
                            Button("Restore \(removed[id] ?? "Item")") { change([id], .restore) }
                        }
                        Divider()
                        Button("Restore All") { change(Set(removed.keys), .restore) }
                    }.labelStyle(.iconOnly).fixedSize().help("Recently Deleted")
                }
            }.controlSize(.large).labelStyle(.titleAndIcon)
            Divider()
            List(selection: $selection) {
                Section("Sources") { sourceRows }
                Section("Reviewers") { reviewerRows }
            }.listStyle(.plain)
            .onChange(of: query) { selection.removeAll() }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if !ids.isEmpty { actions(ids) }
            } primaryAction: { ids in
                if ids.count == 1, let id = ids.first { open(id) }
            }
            .onDeleteCommand { if !selection.isEmpty { deleting = selection } }
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
                   presenting: renaming) { id in
                TextField("Name", text: $name)
                Button("Rename") { change([id], .rename(name)) }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Move \(deleting.count) item(s) to Recently Deleted?", isPresented: Binding(
                get: { !deleting.isEmpty }, set: { if !$0 { deleting.removeAll() } }), presenting: deleting) { ids in
                Button("Move to Recently Deleted", role: .destructive) { change(ids, .delete) }
            } message: { _ in Text("References to deleted sources will be unavailable until restored.") }
            .alert("Couldn’t update the selection. Check the name or destination.", isPresented: $failure) {}
        }
        .padding(24)
        .frame(maxWidth: 960, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
    }

    private func change(_ ids: Set<UUID>, _ action: ManagedImportService.Change) {
        Task {
            do {
                try await imports.service.change(ids, in: folder.id, to: action)
                await imports.load(folder.id)
                navigation.refresh = UUID()
            } catch { failure = true }
        }
    }

    private func open(_ id: UUID) {
        if let item = reviewers.first(where: { $0.id == id }) { edit(item) }
        if let source = sources.first(where: { $0.id == id }), let reading = readings[id] {
            let search = reading.segments.contains { $0.text.localizedStandardContains(query) } ? query : ""
            navigation.page = .source(source, reading, search)
        }
    }

    @ViewBuilder private func actions(_ ids: Set<UUID>) -> some View {
        if ids.count == 1, let id = ids.first {
            Button("Open") { open(id) }
            Button("Rename…") {
                name = sources.first { $0.id == id }?.originalName ?? reviewers.first { $0.id == id }?.title ?? ""
                renaming = id
            }
        }
        if ids.isSubset(of: Set(reviewers.map(\.id))) {
            Button("Duplicate") { change(ids, .duplicate) }
        }
        Menu("Move to") {
            ForEach(folders.filter { $0.id != folder.id }) { target in
                Button(target.name) { change(ids, .move(target.id)) }
            }
        }.disabled(folders.count < 2)
        Button("Delete…", role: .destructive) { deleting = ids }
    }

    private func drag(_ id: UUID) -> LibraryDrag {
        LibraryDrag(folder: folder.id, ids: selection.contains(id) ? selection : [id])
    }

    @ViewBuilder private var sourceRows: some View {
        if let error = imports.statusError {
            Text(error)
            Button("Try Again") { Task { await imports.load(folder.id) } }
        } else if imports.catalog[folder.id] == nil {
            ProgressView("Opening sources…")
        } else if sources.isEmpty {
            Label("Drop a PDF, PowerPoint, Word, text or Markdown file here, or choose Import.", systemImage: "tray.and.arrow.down")
                .foregroundStyle(.secondary).padding(.vertical, 12)
        } else {
            let matches = sources.filter { source in
                query.isEmpty || source.originalName.localizedStandardContains(query) ||
                readings[source.id]?.segments.contains { $0.text.localizedStandardContains(query) } == true
            }
            if matches.isEmpty { Text("No matching sources").foregroundStyle(.secondary) }
            ForEach(matches) { source in sourceRow(source) }
        }
    }

    private func unit(_ type: ManagedDocumentType, count: Int) -> String {
        let name: String = switch type {
        case .pdf: "page"
        case .pptx: "slide"
        case .docx: "paragraph"
        case .md, .txt: "section"
        }
        return count == 1 ? name : name + "s"
    }

    private func sourceRow(_ source: ManagedSource) -> some View {
        let reading = readings[source.id]
        let hit = query.isEmpty ? nil : reading?.segments.first { $0.text.localizedStandardContains(query) }
        return HStack {
            Group {
                HStack(spacing: 14) {
                    Image(systemName: "doc.text").font(.title2).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source.originalName).lineLimit(1).truncationMode(.middle)
                        if let error = errors[source.id] {
                            Text(error).font(.callout)
                        } else if let reading {
                            Text("\(source.type.rawValue.uppercased()) · \(reading.segments.count) \(unit(source.type, count: reading.segments.count)) · Ready")
                                .foregroundStyle(.secondary)
                            if let warning = reading.warning { Text(warning).font(.caption).foregroundStyle(.secondary) }
                            if let hit { Text("\(hit.locator) · \(hit.text)").lineLimit(2) }
                        } else { Text("Processing…").foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if reading != nil {
                        Button("Open", systemImage: "chevron.right") { open(source.id) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }.padding(.vertical, 9).contentShape(Rectangle())
            }
            if errors[source.id] != nil {
                Button("Retry") { errors[source.id] = nil; retry = UUID() }
            }
        }.tag(source.id).draggable(drag(source.id))
    }

    @ViewBuilder private var reviewerRows: some View {
        if loading { ProgressView("Opening reviewers…") }
        else if reviewerError {
            Button("Couldn’t load reviewers. Retry") { Task { await loadReviewers() } }
        } else if reviewers.isEmpty {
            Text("Choose Create Reviewer to generate notes from your sources or start with a blank page.")
                .foregroundStyle(.secondary).padding(.vertical, 12)
        } else {
            let matches = reviewers.filter {
                query.isEmpty || $0.title.localizedStandardContains(query) || $0.text.localizedStandardContains(query)
            }
            if matches.isEmpty { Text("No matching reviewers").foregroundStyle(.secondary) }
            ForEach(matches) { item in
                    HStack(spacing: 14) {
                        Image(systemName: "book").font(.title2).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title.isEmpty ? "Untitled Reviewer" : item.title).lineLimit(2)
                            Text(query.isEmpty ? "\(item.plan?.preset.name ?? "Manual") · Saved locally" : item.text)
                                .lineLimit(2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open", systemImage: "chevron.right") { edit(item) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }.padding(.vertical, 9).contentShape(Rectangle())
                    .tag(item.id).draggable(drag(item.id))
            }
        }
    }
}

struct SourceReader: View {
    let source: ManagedSource
    let reading: Reading
    let service: ManagedImportService
    @State var query = ""
    @State var selected: UUID?
    @State private var copy: URL?
    @State private var preview: URL?
    @State private var failed = false
    let backTitle: String
    let back: () -> Void

    private var results: [Segment] {
        reading.segments.filter { query.isEmpty || $0.text.localizedStandardContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Button(backTitle, systemImage: "chevron.left", action: back).lineLimit(1)
                Text(source.originalName).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if let copy {
                    Button("Quick Look") { preview = copy }
                    Button("Open a Copy") { NSWorkspace.shared.open(copy) }
                }
            }
            if failed { Text("Original unavailable. Showing saved text.") }
            if source.type == .pptx { Text("Quick Look opens the whole presentation where supported. Use extracted slide numbers below.") }
            if let warning = reading.warning { Text(warning).font(.callout) }
            TextField("Find in source", text: $query)
            HSplitView {
                ScrollViewReader { proxy in
                    List(results, selection: $selected) { segment in
                        Text(segment.locator).tag(segment.id).id(segment.id)
                    }
                    .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
                }.frame(minWidth: 120, idealWidth: 160)
                if let segment = results.first(where: { $0.id == selected }) ?? results.first {
                    VStack(alignment: .leading) {
                        Text(segment.locator).font(.headline)
                        if source.type == .pdf, let copy, let index = reading.segments.firstIndex(where: { $0.id == segment.id }) {
                            PagePreview(url: copy, index: index)
                        }
                        ScrollView {
                            Text(segment.text.isEmpty ? "No text" : segment.text)
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding().frame(minWidth: 240)
                } else {
                    Text("No matching text").frame(minWidth: 240)
                }
            }
        }
        .padding()
        .quickLookPreview($preview)
        .task {
            do {
                let file = try await service.previewCopy(source)
                if Task.isCancelled { try? FileManager.default.removeItem(at: file) }
                else { copy = file }
            } catch { failed = true }
        }
        .onDisappear { if let copy { try? FileManager.default.removeItem(at: copy) } }
    }
}

private struct PagePreview: NSViewRepresentable {
    let url: URL
    let index: Int

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.document = PDFDocument(url: url)
        view.autoScales = true
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if let page = view.document?.page(at: index), view.currentPage !== page { view.go(to: page) }
    }
}
