import SwiftUI
import SpecsCore
import SpecsStorage

struct SettingsView: View {
    @Binding var storedAppearance: String

    private var appearance: Binding<AppearancePreference> {
        Binding(
            get: { AppearancePreference(storedValue: storedAppearance) },
            set: { storedAppearance = $0.rawValue }
        )
    }

    var body: some View {
        TabView {
            appearanceForm.tabItem { Label("General", systemImage: "gearshape") }
            ProviderSettings().tabItem { Label("Providers", systemImage: "cpu") }
        }.frame(width: 560, height: 460)
    }

    private var appearanceForm: some View {
        Form {
            Picker("Appearance", selection: appearance) {
                Text("System").tag(AppearancePreference.system)
                Text("Light").tag(AppearancePreference.light)
                Text("Dark").tag(AppearancePreference.dark)
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settings.appearance")
            .accessibilityLabel("Appearance")

            Text("System follows the appearance selected in macOS.")
                .font(.callout)
        }
        .formStyle(.grouped)
        .padding()
    }
}

extension ModelProfile {
    static let storageKey = "specs.providers.v1"

    static func saved(_ data: Data) -> [ModelProfile] {
        (try? JSONDecoder().decode([ModelProfile].self, from: data)) ?? []
    }
}

extension ModelProfile {
    var connectionID: String { kind.rawValue + ":" + (registration ?? endpoint) }
    var label: String {
        if let registration { return "ChatGPT · \(registration.suffix(8))" }
        return kind == .compatible ? "Custom endpoint" : kind.rawValue
    }

    @MainActor static func detectLocal() async {
        for kind in [Kind.ollama, .studio] {
            let defaults = UserDefaults.standard
            if saved(defaults.data(forKey: storageKey) ?? Data()).contains(where: { $0.kind == kind && $0.disconnected != true }) { continue }
            let profile = ModelProfile(kind)
            guard !defaults.bool(forKey: "disabled." + kind.rawValue),
                  let models = try? await ProviderClient().models(profile), let first = models.first,
                  !Task.isCancelled else { continue }
            await MainActor.run {
                var saved = ModelProfile.saved(defaults.data(forKey: storageKey) ?? Data())
                guard !defaults.bool(forKey: "disabled." + kind.rawValue),
                      !saved.contains(where: { $0.kind == kind }) else { return }
                var found = profile
                found.model = first
                saved.append(found)
                defaults.set(try? JSONEncoder().encode(saved), forKey: storageKey)
            }
        }
    }
}

struct SetupLinks: View {
    let kind: ModelProfile.Kind
    var body: some View {
        HStack {
            switch kind {
            case .gemini:
                Link("Get a Gemini key", destination: URL(string: "https://aistudio.google.com/apikey")!)
                Link("Usage and billing", destination: URL(string: "https://aistudio.google.com/usage")!)
            case .router:
                Link("Manage keys", destination: URL(string: "https://openrouter.ai/keys")!)
                Link("Credits", destination: URL(string: "https://openrouter.ai/credits")!)
            case .chatGPT:
                Link("Manage ChatGPT plan", destination: URL(string: "https://chatgpt.com/#settings")!)
            case .openAI:
                Link("API keys", destination: URL(string: "https://platform.openai.com/api-keys")!)
                Link("Billing", destination: URL(string: "https://platform.openai.com/settings/organization/billing/overview")!)
            case .ollama: Link("Get Ollama", destination: URL(string: "https://ollama.com/download")!)
            case .studio: Link("Start LM Studio server", destination: URL(string: "https://lmstudio.ai/docs/developer")!)
            case .compatible: Text("Check the base URL, model access and credits with your provider.")
            }
        }.font(.callout)
    }
}

private struct ProviderSettings: View {
    @AppStorage(ModelProfile.storageKey) private var storage = Data()
    @State private var selected = ModelProfile(.chatGPT)
    @State private var key = ""
    @State private var models: [ProviderClient.Choice] = []
    @State private var status = ""
    @State private var job: Task<Void, Never>?
    @State private var advanced = false
    private var accounts: [ModelProfile] { ModelProfile.saved(storage) }
    private var connected: Bool { accounts.contains { $0.connectionID == selected.connectionID && $0.disconnected != true } }

    var body: some View {
        Form {
            Section("Connections") {
                ForEach([ModelProfile.Kind.chatGPT, .gemini, .router, .ollama, .studio], id: \.self) { row($0) }
                DisclosureGroup("Advanced", isExpanded: $advanced) {
                    row(.openAI)
                    row(.compatible)
                }
            }.disabled(job != nil)
            Section(selected.label) {
                details.disabled(job != nil)
                if let job {
                    HStack { ProgressView().controlSize(.small); Button("Cancel") { job.cancel() } }
                }
                if !status.isEmpty { Text(status).font(.callout) }
                SetupLinks(kind: selected.kind)
            }
        }
        .formStyle(.grouped)
        .task {
            choose(accounts.first { $0.kind == .chatGPT } ?? ModelProfile(.chatGPT))
            await ModelProfile.detectLocal()
        }
        .onDisappear { key = ""; job?.cancel() }
    }

    private func row(_ kind: ModelProfile.Kind) -> some View {
        let account = accounts.first { $0.kind == kind && $0.disconnected != true }
        return Button {
            choose(account ?? accounts.first { $0.kind == kind } ?? ModelProfile(kind))
        } label: {
            HStack {
                Image(systemName: selected.kind == kind ? "largecircle.fill.circle" : "circle").foregroundStyle(.tint)
                Text(ModelProfile(kind).label)
                Spacer()
                Text(account == nil ? "Not connected" : "Connected").foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var details: some View {
        let kind = selected.kind
        if kind == .chatGPT {
            Menu("Choose account") {
                ForEach(accounts.filter { $0.kind == .chatGPT }, id: \.connectionID) { account in
                    Button(account.label) { choose(account) }
                }
                Button("Add account or workspace") { choose(ModelProfile(.chatGPT)) }
            }
            Text("Eligible ChatGPT plans only. Generation uses your plan allowance or credits.").font(.callout)
        }
        if kind == .compatible { TextField("HTTPS API base URL", text: $selected.endpoint).disabled(connected) }
        if !connected && [.gemini, .openAI, .compatible].contains(kind) {
            if kind == .gemini { Text("Create a key in Google AI Studio, then paste it here.").font(.callout) }
            SecureField(kind == .compatible ? "Optional API key" : "API key", text: $key)
        }
        if kind.local { Text("Start the server and load a model on this Mac.").font(.callout) }
        if connected && models.isEmpty && !selected.model.isEmpty {
            Text("Default model · " + selected.model).font(.callout)
        }
        if connected && !models.isEmpty {
            Picker("Default model", selection: $selected.model) {
                ForEach(models) { Text($0.name).tag($0.id) }
            }.onChange(of: selected.model) { if connected { save(selected) } }
        }
        if kind == .compatible { TextField("Model ID", text: $selected.model) }
        HStack {
            if connected {
                Button("Refresh Models") { connect() }
                if kind == .chatGPT { Button("Sign In Again") { connect(renew: true) } }
                Button("Disconnect") { disconnect() }
            } else {
                Button(kind == .chatGPT ? "Continue with ChatGPT" : "Connect") { connect() }
                    .buttonStyle(.borderedProminent)
                    .disabled([.gemini, .openAI].contains(kind) && key.isEmpty)
            }
        }
    }

    private func choose(_ account: ModelProfile) {
        selected = account
        key = ""
        models = []
        status = ""
    }

    private func save(_ value: ModelProfile) {
        var list = accounts.filter { $0.connectionID != value.connectionID }
        list.insert(value, at: 0)
        if let data = try? JSONEncoder().encode(list) { storage = data }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        status = ""
        job = Task {
            defer { job = nil; key = "" }
            do { try await action() }
            catch is CancellationError { status = "Cancelled." }
            catch let error as ProviderFailure { status = error.localizedDescription }
            catch { status = "Connection failed. Check your network or restart the local server." }
        }
    }

    private func connect(renew: Bool = false) {
        run {
            var account = selected
            if !connected || renew {
                if [.chatGPT, .router].contains(account.kind) {
                    account = try await AccountSession.shared.connect(account) { NSWorkspace.shared.open($0) }
                    account.disconnected = false
                    selected = account
                    save(account)
                } else if !key.isEmpty {
                    try await ProviderKeys.shared.update(account, key: key)
                }
            }
            let choices: [ProviderClient.Choice]
            do { choices = try await ProviderClient().catalog(account) }
            catch {
                guard account.kind == .compatible, !account.model.isEmpty, !Task.isCancelled else { throw error }
                status = "Model list unavailable. Using the manually entered ID."
                choices = []
            }
            try Task.checkCancellation()
            if !choices.contains(where: { $0.id == account.model }), let first = choices.first { account.model = first.id }
            guard !account.model.isEmpty else { status = "No models available. Check account access or load a local model."; return }
            account.disconnected = false
            if account.kind.local { UserDefaults.standard.set(false, forKey: "disabled." + account.kind.rawValue) }
            models = choices
            selected = account
            save(account)
            if status.isEmpty { status = "Connected · \(choices.count) models" }
        }
    }

    private func disconnect() {
        run {
            try await AccountSession.shared.disconnect(selected)
            if selected.kind.local { UserDefaults.standard.set(true, forKey: "disabled." + selected.kind.rawValue) }
            selected.disconnected = true
            selected.model = ""
            models = []
            save(selected)
            status = "Disconnected from this Mac."
        }
    }
}
