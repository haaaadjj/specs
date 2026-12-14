import Foundation

public struct ImportQueue: Sendable {
    public struct Job: Identifiable, Sendable {
        public enum State: Equatable, Sendable {
            case queued, importing, duplicate(ManagedSource), imported, reused, failed(String), cancelled
        }

        public let id: UUID
        public let url: URL
        public let folderID: UUID
        public private(set) var choice: DuplicateImportChoice
        public private(set) var state: State

        fileprivate init(url: URL, folderID: UUID) {
            id = UUID()
            self.url = url
            self.folderID = folderID
            choice = .ask
            state = .queued
        }

        fileprivate mutating func transition(to state: State, choice: DuplicateImportChoice? = nil) {
            self.state = state
            if let choice { self.choice = choice }
        }
    }

    public private(set) var jobs: [Job] = []

    public init() {}

    public var hasQueued: Bool { jobs.contains { $0.state == .queued } }
    public var nextDuplicate: Job? { jobs.first { if case .duplicate = $0.state { true } else { false } } }

    public mutating func enqueue(_ urls: [URL], in folderID: UUID) {
        jobs.append(contentsOf: urls.map { Job(url: $0, folderID: folderID) })
    }

    public mutating func beginNext() -> Job? {
        guard !jobs.contains(where: { $0.state == .importing }),
              let index = jobs.firstIndex(where: { $0.state == .queued }) else { return nil }
        jobs[index].transition(to: .importing)
        return jobs[index]
    }

    public mutating func complete(_ id: UUID, with outcome: ManagedImportOutcome) {
        guard let index = jobs.firstIndex(where: { $0.id == id && $0.state == .importing }) else { return }
        switch outcome {
        case .imported: jobs[index].transition(to: .imported)
        case .reused: jobs[index].transition(to: .reused)
        case .duplicate(let existing): jobs[index].transition(to: .duplicate(existing))
        }
    }

    public mutating func fail(_ id: UUID, message: String) {
        if let index = jobs.firstIndex(where: { $0.id == id && $0.state == .importing }) {
            jobs[index].transition(to: .failed(message))
        }
    }

    public mutating func resolveDuplicate(_ id: UUID, choice: DuplicateImportChoice?) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              case .duplicate = jobs[index].state else { return }
        if let choice { jobs[index].transition(to: .queued, choice: choice) }
        else { jobs[index].transition(to: .cancelled) }
    }

    public mutating func retry(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        switch jobs[index].state {
        case .failed, .cancelled: jobs[index].transition(to: .queued, choice: .ask)
        default: break
        }
    }

    public mutating func cancelPending() {
        for index in jobs.indices {
            switch jobs[index].state {
            case .queued, .duplicate: jobs[index].transition(to: .cancelled)
            default: break
            }
        }
    }

    public mutating func cancelActive(_ id: UUID) {
        if let index = jobs.firstIndex(where: { $0.id == id && $0.state == .importing }) {
            jobs[index].transition(to: .cancelled)
        }
    }

    public mutating func clearFinished() {
        jobs.removeAll { $0.state == .imported || $0.state == .reused || $0.state == .cancelled }
    }
}
