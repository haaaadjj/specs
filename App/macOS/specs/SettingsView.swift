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

private struct ProviderSettings: View {
    @AppStorage(ModelProfile.storageKey) private var storage = Data()
    @State private var kind = ModelProfile.Kind.compatible
    @State private var profile = ModelProfile(.compatible)
    @State private var key = ""
    @State private var models: [String] = []
    @State private var status = ""
    @State private var working = false

    var body: some View {
        Form {
            Picker("Provider", selection: $kind) {
                ForEach(ModelProfile.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .onChange(of: kind, initial: true) {
                profile = ModelProfile.saved(storage).first { $0.kind == kind } ?? ModelProfile(kind)
                models = []
                key = ""
                status = ""
            }
            TextField("API base URL", text: $profile.endpoint)
                .disabled(kind == .router)
                .onChange(of: profile.endpoint) { models = []; key = ""; status = "" }
            Text(kind.local ? "Loopback only. Start the local server first." : "Use a trusted HTTPS endpoint. Keys are saved per endpoint in Keychain.")
                .font(.callout).foregroundStyle(.secondary)
            SecureField("New API key", text: $key, prompt: Text("Blank keeps the saved key"))
            HStack {
                Button("Remove Key") {
                    run {
                        try await ProviderKeys.shared.update(profile, key: nil)
                        key = ""
                        status = "Key removed."
                    }
                }
                Spacer()
                Button("Test Connection") {
                    run {
                        models = try await ProviderClient().models(profile)
                        status = "Connected · \(models.count) models"
                        if profile.model.isEmpty, let first = models.first { profile.model = first }
                    }
                }.disabled(!key.isEmpty).help("Save your key first. Testing retrieves model names only.")
            }
            HStack {
                TextField("Model ID", text: $profile.model)
                if !models.isEmpty {
                    Menu("Choose") {
                        ForEach(models, id: \.self) { id in Button(id) { profile.model = id } }
                    }.fixedSize()
                }
            }
            Button("Save Provider") {
                run {
                    _ = try profile.url(models: true)
                    if !key.isEmpty {
                        try await ProviderKeys.shared.update(profile, key: key)
                        key = ""
                    }
                    var saved = ModelProfile.saved(storage).filter { $0.kind != kind }
                    saved.append(profile)
                    storage = try JSONEncoder().encode(saved)
                    status = profile.model.isEmpty ? "Saved. Test the connection or enter a model, then save again." : "Provider saved."
                }
            }.buttonStyle(.borderedProminent)
            if working { ProgressView() }
            if !status.isEmpty { Text(status).font(.callout) }
        }
        .formStyle(.grouped).disabled(working)
        .onDisappear { key = "" }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do { try await operation() }
            catch { status = error.localizedDescription }
        }
    }
}
