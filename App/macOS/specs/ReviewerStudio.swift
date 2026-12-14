import SpecsCore
import SpecsStorage
import SwiftUI

private struct Input: Identifiable {
    let source: ManagedSource
    let reading: Reading
    var enabled: Bool
    var first = 1
    var last: Int
    var id: UUID { source.id }

    var selection: SelectionSnapshot? {
        guard enabled, first <= last, first > 0, last <= reading.segments.count else { return nil }
        return SelectionSnapshot(source: source, segments: Array(reading.segments[(first - 1)..<last]))
    }
}

struct ReviewerStudio: View {
    let folder: LibraryFolder
    let service: ManagedImportService
    let open: (Reviewer) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var inputs: [Input] = []
    @State private var unavailable: [String] = []
    @State private var loading = true
    @State private var preset = Preset()
    @State private var presets: [Preset] = []
    @State private var message: String?
    @State private var preview: Reviewer?
    @State private var job: Task<Void, Never>?
    @State private var progress = 0.0
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Reviewer Studio").font(.title)
                Spacer()
                Button("Close") { dismiss() }.disabled(job != nil || saving)
            }
            Text("Standard · Offline · Source only").font(.headline)
            Text("This engine extracts passages. Translation and supplemental explanations are unavailable.")
            if loading { ProgressView("Preparing sources…") }
            if let message { Text(message).textSelection(.enabled) }
            if let preview {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text((preview.report ?? []).joined(separator: "\n")).font(.callout)
                        Divider()
                        LazyVStack(alignment: .leading) {
                            ForEach(preview.blocks) { block in
                                Text(block.text).font(block.kind == .heading ? .headline : .body)
                                if let ref = block.citation { Text(ref.locator).foregroundStyle(.secondary) }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button("Back to Settings") { self.preview = nil }.disabled(saving)
                    Spacer()
                    Button("Save Draft and Edit") {
                        saving = true
                        Task {
                            do {
                                let saved = try await service.save(preview)
                                dismiss()
                                open(saved)
                            } catch { message = "Could not save. Check storage and retry." }
                            saving = false
                        }
                    }.disabled(preview.blocks.isEmpty || saving).buttonStyle(.borderedProminent)
                }
            } else {
                Form {
                    sourceOptions
                    templateOptions
                }.formStyle(.grouped).disabled(job != nil || loading)
                if let job {
                    HStack {
                        ProgressView(value: progress)
                        Button("Cancel") { job.cancel() }
                    }
                } else {
                    Button("Generate Preview") { generate() }
                        .buttonStyle(.borderedProminent)
                        .disabled(loading || preset.sections.isEmpty || !inputs.contains { $0.selection != nil })
                }
            }
        }
        .padding().frame(minWidth: 720, minHeight: 580)
        .interactiveDismissDisabled(job != nil || saving)
        .task { await load() }
    }

    private var sourceOptions: some View {
        Section("Sources · \(folder.name)") {
            HStack {
                Button("Select Folder") {
                    for i in inputs.indices where inputs[i].last > 0 {
                        inputs[i].enabled = true
                        inputs[i].first = 1
                        inputs[i].last = inputs[i].reading.segments.count
                    }
                }
                Button("Clear Selection") { for i in inputs.indices { inputs[i].enabled = false } }
            }
            ForEach($inputs) { $input in
                VStack(alignment: .leading) {
                    Toggle(input.source.originalName, isOn: $input.enabled)
                    if let warning = input.reading.warning { Text(warning).font(.callout) }
                    if input.enabled {
                        HStack {
                            Stepper(input.reading.segments[input.first - 1].locator,
                                    value: $input.first, in: 1...input.last)
                            Text("through")
                            Stepper(input.reading.segments[input.last - 1].locator,
                                    value: $input.last, in: input.first...input.reading.segments.count)
                        }
                        Text(String(input.reading.segments[input.first - 1].text.prefix(120))).lineLimit(2)
                    }
                }
            }
            ForEach(unavailable.indices, id: \.self) { i in Text(unavailable[i]) }
            if inputs.isEmpty { Text("Import a document with searchable text first.") }
        }
    }

    private var templateOptions: some View {
        Section("Template") {
            Menu("Load Preset") {
                Button("Lecture review") { preset = Preset() }
                Button("Exam practice") {
                    preset = Preset()
                    preset.name = "Exam practice"
                    preset.sections = [.questions, .definitions, .examples]
                }
                ForEach(presets) { item in Button(item.name) { preset = item } }
            }
            TextField("Name", text: $preset.name)
            Picker("Coverage", selection: $preset.coverage) {
                ForEach(Preset.Coverage.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            Picker("Detail", selection: $preset.detail) {
                ForEach(Preset.Detail.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            Picker("Heading and prompt language", selection: $preset.language) {
                ForEach(Preset.Language.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            ForEach(preset.sections, id: \.self) { section in
                HStack {
                    Text(section.title(preset.language))
                    Spacer()
                    Button("Move Up") {
                        if let i = preset.sections.firstIndex(of: section), i > 0 { preset.sections.swapAt(i, i - 1) }
                    }.disabled(section == preset.sections.first)
                    Button("Remove") { preset.sections.removeAll { $0 == section } }
                }
            }
            Menu("Add Section") {
                ForEach(StudySection.allCases.filter { !preset.sections.contains($0) }, id: \.self) { section in
                    Button(section.title(preset.language)) { preset.sections.append(section) }
                }
            }
            Button("Save as New Preset") {
                var copy = preset
                copy.id = UUID()
                Task {
                    do {
                        try await service.storePreset(copy)
                        presets.insert(copy, at: 0)
                        message = "Preset saved."
                    } catch { message = "Unable to save preset." }
                }
            }.disabled(preset.sections.isEmpty || preset.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func load() async {
        defer { loading = false }
        do {
            for source in try await service.sources(in: folder.id) {
                do {
                    let reading = try await service.reading(source)
                    if reading.segments.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                        inputs.append(Input(source: source, reading: reading, enabled: true, last: reading.segments.count))
                    } else { unavailable.append("\(source.originalName) · No searchable text") }
                } catch is CancellationError { return }
                catch { unavailable.append("\(source.originalName) · \(error.localizedDescription)") }
            }
            presets = try await service.presets()
        } catch { message = "Unable to load sources or presets. Reopen Studio to retry." }
    }

    private func generate() {
        message = nil
        progress = 0
        let plan = GenerationPlan(preset: preset, sources: inputs.compactMap(\.selection))
        let readings = Dictionary(uniqueKeysWithValues: inputs.map { ($0.id, $0.reading) })
        job = Task {
            defer { job = nil }
            do {
                let result = try await StandardEngine().generate(plan, readings: readings) { value in
                    Task { @MainActor in progress = value }
                }
                guard !result.blocks.isEmpty else {
                    message = result.report.joined(separator: "\n")
                    return
                }
                var document = Reviewer(folderID: folder.id, title: preset.name, blocks: result.blocks)
                document.plan = plan
                document.report = result.report + unavailable
                preview = document
            } catch is CancellationError { message = "Cancelled before any sections were ready." }
            catch { message = error.localizedDescription }
        }
    }
}
