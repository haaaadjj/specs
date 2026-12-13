import SwiftUI
import SpecsCore

struct SettingsView: View {
    @Binding var storedAppearance: String

    private var appearance: Binding<AppearancePreference> {
        Binding(
            get: { AppearancePreference(storedValue: storedAppearance) },
            set: { storedAppearance = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            Picker("Appearance", selection: appearance) {
                Text("System").tag(AppearancePreference.system)
                Text("Light").tag(AppearancePreference.light)
                Text("Dark").tag(AppearancePreference.dark)
            }
            .accessibilityIdentifier("settings.appearance")
            .accessibilityLabel("Appearance")
            .help("Choose whether specs follows your Mac’s appearance or uses light or dark colors.")

            Text("System follows the appearance selected in macOS.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .padding()
        .frame(width: 420, height: 180)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Appearance settings")
    }
}
