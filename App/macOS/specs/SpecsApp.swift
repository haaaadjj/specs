import SwiftUI
import SpecsCore
import SpecsStorage

@main
struct SpecsApp: App {
    @AppStorage("appearance") private var storedAppearance = AppearancePreference.system.rawValue
    private let repository: SQLiteFolderRepository
    private let importService: ManagedImportService

    init() {
        let directory = Self.libraryDirectory()
        repository = SQLiteFolderRepository(libraryDirectory: directory)
        importService = ManagedImportService(libraryDirectory: directory)
    }

    private static func libraryDirectory() -> URL {
        let support = URL.applicationSupportDirectory
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["SPECS_UI_TEST_LIBRARY_ID"],
           let id = UUID(uuidString: value) {
            return support.appending(path: "specs-ui-tests", directoryHint: .isDirectory)
                .appending(path: id.uuidString, directoryHint: .isDirectory)
        }
        #endif
        return support.appending(path: "specs", directoryHint: .isDirectory)
    }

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
