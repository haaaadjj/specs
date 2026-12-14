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
    @State private var workspace = WorkspaceNavigation()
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
                Section("Folders") {
                    OutlineGroup(nodes, children: \.children) { node in
                        Label(node.folder.name, systemImage: "folder")
                            .tag(Destination.folder(node.id))
                            .contextMenu { folderActions(node.folder) }
                            .dropDestination(for: LibraryDrag.self) { items, _ in
                                guard workspace.atFolder, let folder = selectedFolder, folder.id != node.id,
                                      !items.isEmpty, items.allSatisfy({ $0.folder == folder.id }) else { return false }
                                let ids = Set(items.flatMap(\.ids))
                                let current = workspace
                                Task {
                                    do {
                                        try await imports.service.change(ids, in: folder.id, to: .move(node.id))
                                        await imports.load(folder.id)
                                        current.refresh = UUID()
                                    } catch { failure = "Could not move the selected items." }
                                }
                                return true
                            }
                    }
                }
            }
            .disabled(workspace.locked)
            .safeAreaInset(edge: .bottom) {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("specs")
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
            .accessibilityLabel("Sidebar")
        } detail: {
            detail
                .navigationTitle(selectedFolder?.name ?? "Library")
                .dropDestination(for: URL.self) { urls, _ in
                    guard workspace.atFolder, !urls.isEmpty, let folder = selectedFolder else { return false }
                    imports.enqueue(urls, in: folder.id)
                    return true
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if workspace.atFolder && !imports.queue.jobs.isEmpty {
                        LibraryImportPanel(imports: imports)
                    }
                }
                .toolbar {
                    if workspace.atFolder {
                        Button("New Folder", systemImage: "folder.badge.plus") { begin(.create, folder: selectedFolder) }
                            .keyboardShortcut("n", modifiers: [.command, .shift])
                            .disabled(!loaded || busy)
                        if let folder = selectedFolder {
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
        }
        .frame(minWidth: 800, minHeight: 520)
        .task { run {} }
        .onChange(of: selection) { workspace = WorkspaceNavigation() }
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
            FolderWorkspace(folder: folder, folders: folders, imports: imports, navigation: workspace) {
                importDestination = folder.id
                showingFilePicker = true
            }
            .id(folder.id)
        } else if folders.isEmpty {
            ContentUnavailableView {
                Label("Your library is empty", systemImage: "books.vertical")
            } description: {
                Text("Create a folder to organize and import materials.")
                    .foregroundStyle(.primary)
            } actions: {
                Button("New Folder") { begin(.create, folder: nil) }.buttonStyle(.borderedProminent)
            }
            .accessibilityIdentifier("library.empty")
        } else {
            List(folders) { folder in
                Button { selection = .folder(folder.id) } label: {
                    Label(folderPath(folder), systemImage: "folder")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.navigationTitle("Library")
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
