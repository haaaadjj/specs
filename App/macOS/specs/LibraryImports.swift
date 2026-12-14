import Observation
import SpecsCore
import SpecsStorage
import SwiftUI
import UniformTypeIdentifiers

@Observable
@MainActor
final class LibraryImports {
    private let service: ManagedImportService
    private(set) var queue = ImportQueue()
    private(set) var progress: Double = 0
    private(set) var catalog: [UUID: [ManagedSource]] = [:]
    var statusError: String?
    private var worker: Task<Void, Never>?

    init(service: ManagedImportService) { self.service = service }

    var isRunning: Bool { worker != nil }

    static let fileTypes: [UTType] = [
        .pdf, .plainText, UTType(filenameExtension: "md"), UTType(filenameExtension: "docx"),
        UTType(filenameExtension: "pptx")
    ].compactMap { $0 }

    func enqueue(_ urls: [URL], in folder: UUID) {
        queue.enqueue(urls, in: folder)
        start()
    }

    func retry(_ id: UUID) {
        queue.retry(id)
        start()
    }

    func resolve(_ id: UUID, choice: DuplicateImportChoice?) {
        queue.resolveDuplicate(id, choice: choice)
        start()
    }

    func cancel() {
        queue.cancelPending()
        worker?.cancel()
    }

    func clearFinished() { queue.clearFinished() }

    func load(_ folder: UUID) async {
        do {
            catalog[folder] = try await service.sources(in: folder)
            statusError = nil
        } catch is CancellationError {
            return
        } catch {
            statusError = error.localizedDescription
        }
    }

    private func start() {
        guard worker == nil, queue.hasQueued else { return }
        worker = Task { [weak self] in await self?.consume() }
    }

    private func consume() async {
        defer {
            worker = nil
            start()
        }
        while !Task.isCancelled, let job = queue.beginNext() {
            let result = await importWithProgress(job)
            switch result {
            case .success(let outcome):
                queue.complete(job.id, with: outcome)
                if case .imported = outcome { await load(job.folderID) }
            case .failure(let error) where error is CancellationError:
                queue.cancelActive(job.id)
            case .failure(let error):
                queue.fail(job.id, message: error.localizedDescription)
            }
        }
    }

    private func importWithProgress(_ job: ImportQueue.Job) async -> Result<ManagedImportOutcome, Error> {
        progress = 0
        let (updates, sink) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
        async let observer: Void = observe(updates)
        let result: Result<ManagedImportOutcome, Error>
        do {
            result = .success(try await service.importFile(job.url, into: job.folderID, duplicate: job.choice) { done, total in
                if total > 0 { sink.yield(Double(done) / Double(total)) }
            })
        } catch {
            result = .failure(error)
        }
        sink.finish()
        await observer
        return result
    }

    private func observe(_ updates: AsyncStream<Double>) async {
        for await value in updates { progress = value }
    }
}

struct LibraryImportPanel: View {
    let imports: LibraryImports

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Imports").font(.headline)
                Spacer()
                if imports.isRunning || imports.queue.nextDuplicate != nil {
                    Button("Cancel Imports") { imports.cancel() }
                }
                Button("Clear Finished") { imports.clearFinished() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(imports.queue.jobs) { job in
                        HStack {
                            Text(job.url.lastPathComponent).lineLimit(1)
                            Spacer()
                            state(for: job)
                        }
                    }
                }
            }
            .frame(maxHeight: 132)
        }
        .padding(12)
        .background(.bar)
    }

    @ViewBuilder private func state(for job: ImportQueue.Job) -> some View {
        switch job.state {
        case .queued:
            Text("Queued")
        case .importing:
            ProgressView("Importing", value: imports.progress).frame(maxWidth: 140)
        case .duplicate(let existing):
            Text("Already imported as \(existing.originalName)")
            Menu("Choose Copy") {
                Button("Reuse Existing Copy") { imports.resolve(job.id, choice: .reuse(existing.id)) }
                Button("Import Again") { imports.resolve(job.id, choice: .importAgain) }
                Button("Skip") { imports.resolve(job.id, choice: nil) }
            }
        case .imported:
            Text("Imported")
        case .reused:
            Text("Kept existing copy")
        case .failed(let detail):
            Text(detail).multilineTextAlignment(.trailing)
            Button("Retry") { imports.retry(job.id) }
        case .cancelled:
            Text("Cancelled")
            Button("Retry") { imports.retry(job.id) }
        }
    }
}
