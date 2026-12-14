import SpecsCore
import SpecsStorage
import SwiftUI

struct LibraryView: View {
    private enum Destination: Hashable { case library, folder(UUID) }
    private enum Edit: Hashable, Identifiable {
        case create, rename, move

        var id: Self { self }
        var title: String {
            switch self {
            case .create: "New Folder"
            case .rename: "Rename Folder"
            case .move: "Move Folder"
            }
        }
    }

    private struct Node: Identifiable {
        let folder: LibraryFolder
        let children: [Node]?
        var id: UUID { folder.id }
    }

    let repository: any FolderRepository
    @State private var imports: LibraryImports
    @State private var selection: Destination? = .library
    @State private var folders: [LibraryFolder] = []
    @State private var recentlyDeleted: [LibraryFolder] = []
    @State private var edit: Edit?
    @State private var editedFolder: LibraryFolder?
    @State private var pendingDelete: LibraryFolder?
    @State private var confirmDelete = false
    @State private var name = ""
    @State private var parent: UUID?
    @State private var failure: String?
    @State private var loaded = false
    @State private var busy = false
    @State private var showingFilePicker = false
    @State private var importDestination: UUID?

    init(repository: any FolderRepository, importService: ManagedImportService) {
        self.repository = repository
        _imports = State(initialValue: LibraryImports(service: importService))
    }

    private var selectedFolder: LibraryFolder? {
        guard case .folder(let id) = selection else { return nil }
        return folders.first { $0.id == id }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("Library", systemImage: "books.vertical")
                    .tag(Destination.library)
                    .accessibilityIdentifier("library.sidebar")
                OutlineGroup(nodes, children: \.children) { node in
                    Label(node.folder.name, systemImage: "folder")
                        .tag(Destination.folder(node.id))
                        .contextMenu { folderActions(node.folder) }
                }
            }
            .navigationTitle("specs")
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
            .accessibilityLabel("Sidebar")
        } detail: {
            detail
                .navigationTitle(selectedFolder?.name ?? "Library")
                .dropDestination(for: URL.self) { urls, _ in
                    guard !urls.isEmpty, let folder = selectedFolder else { return false }
                    imports.enqueue(urls, in: folder.id)
                    return true
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !imports.queue.jobs.isEmpty { LibraryImportPanel(imports: imports) }
                }
                .toolbar {
                    Button("New Folder", systemImage: "folder.badge.plus") { begin(.create, folder: selectedFolder) }
                        .keyboardShortcut("n", modifiers: [.command, .shift])
                        .disabled(!loaded || busy)
                    if let folder = selectedFolder {
                        Button("Import Files", systemImage: "square.and.arrow.down") {
                            importDestination = folder.id
                            showingFilePicker = true
                        }
                        .keyboardShortcut("i", modifiers: .command)
                        Menu("Folder Actions", systemImage: "ellipsis.circle") { folderActions(folder) }
                            .disabled(!loaded || busy)
                    }
                    if let deleted = recentlyDeleted.last {
                        Button("Undo Delete", systemImage: "arrow.uturn.backward") {
                            run {
                                try await repository.restoreFolder(deleted)
                                recentlyDeleted.removeLast()
                                selection = .folder(deleted.id)
                            }
                        }
                        .disabled(busy)
                    }
                }
        }
        .frame(minWidth: 640, minHeight: 420)
        .task { run {} }
        .task(id: selectedFolder?.id) {
            if let folder = selectedFolder { await imports.load(folder.id) }
        }
        .fileImporter(isPresented: $showingFilePicker, allowedContentTypes: LibraryImports.fileTypes,
                      allowsMultipleSelection: true) { result in
            guard let destination = importDestination else { return }
            importDestination = nil
            switch result {
            case .success(let urls): imports.enqueue(urls, in: destination)
            case .failure: failure = ManagedImportError.sourceUnavailable.localizedDescription
            }
        }
        .sheet(item: $edit) { operation in
            VStack(alignment: .leading, spacing: 16) {
                Text(operation.title).font(.headline)
                if operation == .move, let folder = editedFolder {
                    Picker("Destination", selection: $parent) {
                        Text("Library").tag(UUID?.none)
                        ForEach(moveDestinations(for: folder)) { destination in
                            Text(folderPath(destination)).tag(Optional(destination.id))
                        }
                    }
                } else {
                    TextField("Folder Name", text: $name)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { edit = nil }.keyboardShortcut(.cancelAction)
                    Button(operation == .create ? "Create" : "Save") { save(operation) }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(minWidth: 330)
        }
        .confirmationDialog("Delete Empty Folder?", isPresented: $confirmDelete, presenting: pendingDelete) { folder in
            Button("Delete Folder", role: .destructive) {
                run {
                    let removed = try await repository.removeEmptyFolder(folder.id)
                    recentlyDeleted.append(removed)
                    if selection == .folder(folder.id) {
                        selection = folder.parentID.map(Destination.folder) ?? .library
                    }
                }
            }
        } message: { folder in
            Text("Delete “\(folder.name)”? You can undo this while the app is open.")
        }
        .alert("Library Error", isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    @ViewBuilder
    private var detail: some View {
        if !loaded {
            if busy {
                ProgressView("Opening Library…")
            } else {
                ContentUnavailableView {
                    Label("Library Unavailable", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try Again") { run {} }
                }
            }
        } else if let folder = selectedFolder {
            if let error = imports.statusError {
                ContentUnavailableView {
                    Label("Materials Unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await imports.load(folder.id) } }
                }
            } else if let sources = imports.catalog[folder.id] {
                if sources.isEmpty {
                    ContentUnavailableView {
                        Label("No materials in this folder", systemImage: "folder")
                    } description: {
                        Text("Choose Import Files or drop supported files here.")
                    }
                } else {
                    List(sources) { source in
                        Label {
                            VStack(alignment: .leading) {
                                Text(source.originalName)
                                Text(source.availability == .imported ? "Imported · Extraction not available yet" : "Original Missing")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "doc")
                        }
                    }
                }
            } else {
                ProgressView("Opening Folder…")
            }
        } else if folders.isEmpty {
            ContentUnavailableView {
                Label("Your library is empty", systemImage: "books.vertical")
            } description: {
                Text("Create a folder to organize and import materials.")
                    .foregroundStyle(.primary)
            }
            .accessibilityIdentifier("library.empty")
        } else {
            ContentUnavailableView("Choose a folder", systemImage: "folder")
        }
    }

    @ViewBuilder
    private func folderActions(_ folder: LibraryFolder) -> some View {
        Button("New Subfolder") { begin(.create, folder: folder) }.disabled(busy)
        Button("Rename…") { begin(.rename, folder: folder) }.disabled(busy)
        Button("Move…") { begin(.move, folder: folder) }.disabled(busy)
        Button("Delete…", role: .destructive) {
            pendingDelete = folder
            confirmDelete = true
        }
        .disabled(busy)
    }

    private var nodes: [Node] {
        let byParent = Dictionary(grouping: folders, by: \.parentID)
        func children(of parentID: UUID?) -> [Node] {
            (byParent[parentID] ?? []).map { folder in
                let descendants = children(of: folder.id)
                return Node(folder: folder, children: descendants.isEmpty ? nil : descendants)
            }
        }
        return children(of: nil)
    }

    private func folderPath(_ folder: LibraryFolder) -> String {
        let byID = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        var current: LibraryFolder? = folder
        var seen: Set<UUID> = []
        var names: [String] = []
        while let item = current, seen.insert(item.id).inserted {
            names.append(item.name)
            current = item.parentID.flatMap { byID[$0] }
        }
        return names.reversed().joined(separator: " / ")
    }

    private func moveDestinations(for folder: LibraryFolder) -> [LibraryFolder] {
        let byID = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        return folders.filter { candidate in
            var current: LibraryFolder? = candidate
            var seen: Set<UUID> = []
            while let item = current, seen.insert(item.id).inserted {
                if item.id == folder.id { return false }
                current = item.parentID.flatMap { byID[$0] }
            }
            return true
        }
    }

    private func begin(_ operation: Edit, folder: LibraryFolder?) {
        editedFolder = folder
        name = operation == .rename ? folder?.name ?? "" : ""
        parent = operation == .create ? folder?.id : folder?.parentID
        edit = operation
    }

    private func save(_ operation: Edit) {
        let enteredName = name
        let destination = parent
        let folder = editedFolder
        edit = nil
        run {
            switch operation {
            case .create:
                let created = try await repository.createFolder(named: enteredName, in: destination)
                selection = .folder(created.id)
            case .rename:
                guard let folder else { throw LibraryFolderError.missingFolder }
                try await repository.renameFolder(folder.id, to: enteredName)
            case .move:
                guard let folder else { throw LibraryFolderError.missingFolder }
                try await repository.moveFolder(folder.id, to: destination)
            }
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await action()
            } catch {
                failure = error.localizedDescription
            }
            do {
                folders = try await repository.folders()
                loaded = true
            } catch {
                loaded = false
                if failure == nil { failure = error.localizedDescription }
            }
        }
    }
}
