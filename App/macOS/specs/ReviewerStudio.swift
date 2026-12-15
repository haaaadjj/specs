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

private extension Preset {
    static let formats: [Preset] = {
        var full = Preset()
        full.name = "Comprehensive"
        full.coverage = .comprehensive
        full.detail = .detailed
        var quick = Preset()
        quick.name = "Quick review"
        quick.coverage = .focused
        quick.detail = .concise
        quick.sections = [.concepts, .definitions, .lists]
        var exam = Preset()
        exam.name = "Exam preparation"
        exam.sections = [.definitions, .concepts, .examples, .questions]
        return [full, quick, exam]
    }()
}

struct ReviewerStudio: View {
    let folder: LibraryFolder
    let service: ManagedImportService
    let open: (Reviewer) -> Void
    @Binding var busy: Bool
    let back: () -> Void
    private let formats = Preset.formats
    @State private var advanced = false
    @State private var title = ""
    @AppStorage(ModelProfile.storageKey) private var profiles = Data()
    @State private var connection = ""
    @State private var model = ""
    @State private var choices: [ProviderClient.Choice] = []
    @State private var fetching = false
    private var accounts: [ModelProfile] { ModelProfile.saved(profiles).filter { $0.disconnected != true } }
    private var account: ModelProfile? { accounts.first { $0.connectionID == connection } }
    private var provider: ModelProfile.Kind? { account?.kind }
    @State private var enhanced = false
    @State private var pending: ModelRequest?
    @State private var inputs: [Input] = []
    @State private var unavailable: [String] = []
    @State private var loading = true
    @State private var preset = Preset.formats[0]
    @State private var presets: [Preset] = []
    @State private var message: String?
    @State private var preview: Reviewer?
    @State private var job: Task<Void, Never>?
    @State private var progress = 0.0
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(folder.name, systemImage: "chevron.left", action: back).lineLimit(1).disabled(busy)
                Spacer()
                if preview == nil && pending == nil {
                    Button("Start Blank", systemImage: "square.and.pencil") {
                        open(Reviewer(folderID: folder.id, title: title.isEmpty ? "Untitled Reviewer" : title))
                    }.disabled(busy)
                }
            }
            Text(preview == nil ? "Create Reviewer" : "Review Draft").font(.largeTitle.bold())
            if preview == nil && pending == nil {
                TextField("Reviewer title (optional)", text: $title).textFieldStyle(.roundedBorder).disabled(busy)
            }
            if loading { ProgressView("Preparing sources…") }
            if let message { Text(message).textSelection(.enabled) }
            if let pending {
                TransmissionReview(request: pending, cancel: { self.pending = nil }) {
                    self.pending = nil
                    generate(pending.plan, authorization: pending)
                }
            } else if let preview {
                Text(preview.title).font(.title2).lineLimit(2)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text((preview.report ?? []).joined(separator: "\n")).font(.callout)
                        Divider()
                        LazyVStack(alignment: .leading) {
                            ForEach(preview.blocks) { block in
                                Text(block.text).font(block.kind == .heading ? .headline : .body)
                                if let ref = block.citation {
                                    let name = inputs.first { $0.id == ref.sourceID }?.source.originalName ?? "Source"
                                    Text("\(name) · \(ref.locator)").lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button("Back to Settings") { self.preview = nil }.disabled(saving)
                    Spacer()
                    Button("Save Draft and Edit") {
                        busy = true
                        saving = true
                        Task {
                            do {
                                let saved = try await service.save(preview)
                                busy = false
                                open(saved)
                            } catch { message = "Could not save. Check storage and retry." }
                            busy = false
                            saving = false
                        }
                    }.disabled(preview.blocks.isEmpty || saving).buttonStyle(.borderedProminent)
                }
            } else {
                Form {
                    sourceOptions
                    templateOptions
                    engineOptions
                }.formStyle(.grouped).disabled(job != nil || loading)
                if let job {
                    HStack {
                        ProgressView(value: progress)
                        Button("Cancel") { job.cancel() }
                    }
                } else {
                    Label(provider?.rawValue ?? "Standard · Offline · No AI required", systemImage: "cpu").foregroundStyle(.secondary)
                    Button { prepare() } label: {
                        Text(provider == nil ? "Generate Reviewer" : "Review Request…").frame(maxWidth: .infinity)
                    }.controlSize(.large)
                        .buttonStyle(.borderedProminent)
                        .disabled(loading || fetching || preset.sections.isEmpty || !inputs.contains { $0.selection != nil })
                }
            }
        }
        .padding(20).frame(maxWidth: 820).frame(maxWidth: .infinity)
        .task { await load() }
    }

    private var sourceOptions: some View {
        Section("Sources · \(inputs.filter { $0.enabled }.count) selected") {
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
                        DisclosureGroup("Range · \(input.first)–\(input.last) of \(input.reading.segments.count)") {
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
            }
            ForEach(unavailable.indices, id: \.self) { i in Text(unavailable[i]) }
            if !loading && inputs.isEmpty { Text("Return to the folder to import searchable text, or choose Start Blank.") }
        }
    }

    private var templateOptions: some View {
        Section("Reviewer format") {
            ForEach(formats) { format in
                Button { preset = format } label: {
                    HStack(spacing: 10) {
                        Image(systemName: preset.id == format.id ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(format.name).font(.headline)
                            Text(summary(format)).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.contentShape(Rectangle()).padding(.vertical, 4)
                }.buttonStyle(.plain)
            }
            Menu("More Presets") {
                Button("Lecture review") { preset = Preset() }
                Button("Exam practice") {
                    preset = Preset()
                    preset.name = "Exam practice"
                    preset.sections = [.questions, .definitions, .examples]
                }
                ForEach(presets) { item in Button(item.name) { preset = item } }
            }
            if !formats.contains(where: { $0.id == preset.id }) { Text(preset.name).font(.headline) }
            Picker("Coverage", selection: $preset.coverage) {
                Text("Key topics").tag(Preset.Coverage.focused)
                Text("Balanced").tag(Preset.Coverage.balanced)
                Text("All topics").tag(Preset.Coverage.comprehensive)
            }.pickerStyle(.segmented)
            DisclosureGroup("Advanced options", isExpanded: $advanced) { advancedOptions }
        }
    }

    private func summary(_ format: Preset) -> String {
        switch format.coverage {
        case .comprehensive: "Detailed notes across the selected material."
        case .focused: "Short notes on key topics."
        case .balanced: "Definitions, examples and practice questions."
        }
    }

    @ViewBuilder private var advancedOptions: some View {
        Text("Source excerpts stay in their original language. Translation and supplemental explanations are unavailable.")
            .font(.callout).foregroundStyle(.secondary)
        TextField("Preset name", text: $preset.name)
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

    private var engineOptions: some View {
        Section("Generation") {
            Picker("Engine", selection: $connection) {
                Text("Standard · Offline").tag("")
                ForEach(accounts, id: \.connectionID) { Text($0.label).tag($0.connectionID) }
            }
            .task { await ModelProfile.detectLocal() }
            .task(id: account) {
                model = ""
                choices = []
                fetching = false
                guard let account else { return }
                fetching = true
                defer { if !Task.isCancelled { fetching = false } }
                do {
                    let catalog = try await ProviderClient().catalog(account)
                    try Task.checkCancellation()
                    choices = catalog
                    model = catalog.contains { $0.id == account.model } ? account.model : catalog.first?.id ?? ""
                    if model.isEmpty { message = "No available models. Check provider access." }
                } catch {
                    if !Task.isCancelled {
                        if account.kind == .compatible { model = account.model }
                        message = error.localizedDescription
                    }
                }
            }
            SettingsLink { Text("Manage Connections…") }
            if let kind = provider {
                if fetching { ProgressView("Finding models…") }
                if !choices.isEmpty {
                    Picker("Model", selection: $model) {
                        ForEach(choices) { Text($0.name).tag($0.id) }
                    }
                } else if kind == .compatible { TextField("Model ID", text: $model) }
                if message != nil { SetupLinks(kind: kind) }
                if !model.isEmpty {
                    Picker("Mode", selection: $enhanced) {
                        Text("Source only").tag(false)
                        Text("Enhanced").tag(true)
                    }.pickerStyle(.segmented)
                    Text(enhanced ? "Additional model explanations are labeled Supplemental." : "Only exact source excerpts are accepted as evidence.")
                        .font(.callout)
                }
            }
        }
    }

    private func prepare() {
        message = nil
        var profile = account
        if !connection.isEmpty && profile == nil { message = "Reconnect the provider or select Standard."; return }
        profile?.model = model
        if provider != nil && (profile?.model.isEmpty ?? true) {
            message = "Choose and save a model in Settings → Providers."
            return
        }
        let plan = GenerationPlan(preset: preset, sources: inputs.compactMap(\.selection), provider: profile, enhanced: enhanced)
        if provider == nil { generate(plan, authorization: nil); return }
        do {
            pending = try ModelRequest(plan, readings: Dictionary(uniqueKeysWithValues: inputs.map { ($0.id, $0.reading) }))
        } catch { message = error.localizedDescription }
    }

    private func generate(_ plan: GenerationPlan, authorization: ModelRequest?) {
        progress = 0
        let readings = Dictionary(uniqueKeysWithValues: inputs.map { ($0.id, $0.reading) })
        busy = true
        job = Task {
            defer { job = nil; busy = false }
            do {
                let engine = plan.engineForRequest(authorization)
                let result = try await engine.generate(plan, readings: readings) { value in
                    Task { @MainActor in progress = value }
                }
                guard !result.blocks.isEmpty else {
                    message = result.report.joined(separator: "\n")
                    return
                }
                let selected = inputs.filter { $0.enabled }
                let topic = selected.count == 1 ? (selected[0].source.originalName as NSString).deletingPathExtension : folder.name
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                var document = Reviewer(folderID: folder.id, title: name.isEmpty ? "\(topic) · \(preset.name)" : name,
                                        blocks: result.blocks)
                document.plan = plan
                document.report = result.report + unavailable
                preview = document
            } catch is CancellationError { message = "Cancelled before any sections were ready." }
            catch { message = error.localizedDescription }
        }
    }
}

extension GenerationPlan {
    func engineForRequest(_ approved: ModelRequest?) -> any GenerationEngine {
        if provider == nil { return StandardEngine() }
        return ModelEngine(client: ProviderClient(), authorized: approved)
    }
}

struct TransmissionReview: View {
    let request: ModelRequest
    let cancel: () -> Void
    let send: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Authorize this request").font(.title2.bold())
            Text("\(request.profile.kind.rawValue) · \(request.profile.model)").textSelection(.enabled)
            Text(request.profile.endpoint).textSelection(.enabled)
            if request.profile.kind == .chatGPT { Text(request.profile.label + " · Uses ChatGPT plan allowance or credits") }
            Text(request.plan.enhanced == true ? "Enhanced · Supplemental explanations allowed" : "Source only")
            Text("The text below will be sent once per section (\(request.plan.preset.sections.count) requests), with temporary IDs and generation settings. No original files or attachments.")
            Text(request.profile.kind.local
                 ? "Verify your local server uses a local model. It may forward requests."
                 : "This sends document text to an external service. Its retention rules and usage fees apply.")
                .foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(request.segments) { segment in
                        Text(segment.locator).font(.headline)
                        Text(verbatim: segment.text).textSelection(.enabled)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Cancel", action: cancel)
                Spacer()
                Button("Authorize and Send", action: send).buttonStyle(.borderedProminent)
            }
        }.padding()
    }
}
