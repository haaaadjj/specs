import SwiftUI
import SpecsCore
import SpecsStorage

@main
struct SpecsApp: App {
    @AppStorage("appearance") private var storedAppearance = AppearancePreference.system.rawValue
    private let repository = SQLiteFolderRepository()
    private let importService = ManagedImportService(
        libraryDirectory: URL.applicationSupportDirectory.appending(path: "specs", directoryHint: .isDirectory)
    )

    private var colorScheme: ColorScheme? {
        switch AppearancePreference(storedValue: storedAppearance) {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var body: some Scene {
        Window("specs", id: "library") {
            LibraryView(repository: repository, importService: importService)
                .preferredColorScheme(colorScheme)
                .background(WindowContentAccessibilityLabel(label: "Library workspace"))
        }
        .defaultSize(width: 960, height: 640)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .help) {}
        }

        Settings {
            SettingsView(storedAppearance: $storedAppearance)
                .preferredColorScheme(colorScheme)
                .background(WindowContentAccessibilityLabel(label: "Appearance settings"))
        }
    }
}
