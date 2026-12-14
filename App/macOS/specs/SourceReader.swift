import PDFKit
import QuickLook
import SpecsCore
import SpecsStorage
import SwiftUI

struct SourceList: View {
    let sources: [ManagedSource]
    let service: ManagedImportService
    @State private var readings: [UUID: Reading] = [:]
    @State private var errors: [UUID: String] = [:]
    @State private var query = ""
    @State private var opened: ManagedSource?
    @State private var retry = UUID()

    var body: some View {
        List {
            ForEach(sources) { source in
                let result = readings[source.id]
                let hit = result?.segments.first { $0.text.localizedStandardContains(query) }
                if query.isEmpty || source.originalName.localizedStandardContains(query) || hit != nil {
                    HStack {
                        Image(systemName: "doc.text")
                        VStack(alignment: .leading) {
                            Text(source.originalName)
                            if let error = errors[source.id] {
                                Text(error)
                            } else if let result {
                                Text("\(result.segments.count) segments · Ready").foregroundStyle(.secondary)
                                if let warning = result.warning { Text(warning).font(.callout) }
                                if !query.isEmpty, let hit { Text("\(hit.locator) · \(hit.text)").lineLimit(2) }
                            } else {
                                Text("Processing…").foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if errors[source.id] != nil {
                            Button("Retry") { errors[source.id] = nil; retry = UUID() }
                        } else {
                            Button("Preview") { opened = source }.disabled(result == nil)
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Search folder sources")
        .task(id: sources.map(\.id) + [retry]) {
            for source in sources where readings[source.id] == nil && errors[source.id] == nil {
                do { readings[source.id] = try await service.reading(source) }
                catch is CancellationError { return }
                catch { errors[source.id] = error.localizedDescription }
            }
        }
        .sheet(item: $opened) { source in
            if let result = readings[source.id] {
                SourceReader(source: source, reading: result, service: service, query: query)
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
    @Environment(\.dismiss) private var dismiss

    private var results: [Segment] {
        reading.segments.filter { query.isEmpty || $0.text.localizedStandardContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(source.originalName).font(.headline)
                Spacer()
                if let copy {
                    Button("Quick Look") { preview = copy }
                    Button("Open a Copy") { NSWorkspace.shared.open(copy) }
                }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if failed { Text("Original unavailable. Showing saved text.") }
            if source.type == .pptx { Text("Quick Look opens the whole presentation where supported. Use extracted slide numbers below.") }
            if let warning = reading.warning { Text(warning).font(.callout) }
            TextField("Find in source", text: $query)
            HSplitView {
                List(results, selection: $selected) { segment in
                    Text(segment.locator).tag(segment.id)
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
                    }.padding().frame(minWidth: 350)
                } else {
                    Text("No matching text").frame(minWidth: 350)
                }
            }
        }
        .padding().frame(minWidth: 720, minHeight: 480)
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
