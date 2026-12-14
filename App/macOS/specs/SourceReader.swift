import PDFKit
import QuickLook
import SpecsCore
import SpecsStorage
import SwiftUI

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

    var atFolder: Bool {
        if case .folder = page { return true }
        return false
    }

    var locked: Bool {
        if case .editor(let session) = page { return session.dirty || session.saving }
        return studioBusy
    }
}

struct FolderWorkspace: View {
    let folder: LibraryFolder
    let imports: LibraryImports
    @Bindable var navigation: WorkspaceNavigation
    let chooseFiles: () -> Void
    @State private var query = ""
    @State private var reviewers: [Reviewer] = []
    @State private var reviewerError = false
    @State private var loading = true
    @State private var readings: [UUID: Reading] = [:]
    @State private var errors: [UUID: String] = [:]
    @State private var retry = UUID()

    private var sources: [ManagedSource] { imports.catalog[folder.id] ?? [] }

    var body: some View {
        switch navigation.page {
        case .folder:
            overview
                .searchable(text: $query, prompt: "Search sources and reviewers")
                .task { await loadReviewers() }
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
        do { reviewers = try await imports.service.reviewers(in: folder.id); reviewerError = false }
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
            }.controlSize(.large).labelStyle(.titleAndIcon)
            Divider()
            List {
                Section("Sources") { sourceRows }
                Section("Reviewers") { reviewerRows }
            }.listStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: 960, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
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
            Button {
                if let reading { navigation.page = .source(source, reading, hit == nil ? "" : query) }
            } label: {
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
                    if reading != nil { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                }.padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(reading == nil)
            if errors[source.id] != nil {
                Button("Retry") { errors[source.id] = nil; retry = UUID() }
            }
        }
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
                Button { edit(item) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "book").font(.title2).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title.isEmpty ? "Untitled Reviewer" : item.title).lineLimit(2)
                            Text(query.isEmpty ? "\(item.plan?.preset.name ?? "Manual") · Saved locally" : item.text)
                                .lineLimit(2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }.padding(.vertical, 9).contentShape(Rectangle())
                }.buttonStyle(.plain)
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
