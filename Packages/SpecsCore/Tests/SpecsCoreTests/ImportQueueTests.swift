import Foundation
import SpecsCore
import Testing

struct ImportQueueTests {
    @Test func retryUsesOriginalDestinationAndNeverRequeuesSuccessfulJobs() throws {
        let folder = UUID()
        var queue = ImportQueue()
        queue.enqueue([url("ok.txt"), url("denied.txt"), url("disk.txt")], in: folder)
        let firstJob = queue.beginNext()
        let first = try #require(firstJob)
        let concurrent = queue.beginNext()
        #expect(concurrent == nil)
        queue.complete(first.id, with: .imported(source(folder)))
        let deniedJob = queue.beginNext()
        let denied = try #require(deniedJob)
        queue.fail(denied.id, message: "The selected file could not be read.")
        let diskJob = queue.beginNext()
        let disk = try #require(diskJob)
        queue.fail(disk.id, message: "The managed library could not be updated.")

        queue.retry(first.id)
        queue.retry(disk.id)
        let retriedJob = queue.beginNext()
        let retried = try #require(retriedJob)
        #expect(retried.id == disk.id)
        #expect(retried.url == disk.url)
        #expect(retried.folderID == folder)
        #expect(queue.jobs[0].state == .imported)
        #expect(queue.jobs[1].state == .failed("The selected file could not be read."))
    }

    @Test func duplicateChoiceAndBatchCancellationKeepCompletedWork() throws {
        let folder = UUID()
        let existing = source(folder)
        var queue = ImportQueue()
        queue.enqueue([url("duplicate.txt"), url("second.txt"), url("third.txt")], in: folder)
        let duplicateJob = queue.beginNext()
        let duplicate = try #require(duplicateJob)
        queue.complete(duplicate.id, with: .duplicate(existing))
        #expect(queue.nextDuplicate?.id == duplicate.id)
        queue.resolveDuplicate(duplicate.id, choice: .reuse(existing.id))
        let reuseJob = queue.beginNext()
        let reuse = try #require(reuseJob)
        if case .reuse(let id) = reuse.choice { #expect(id == existing.id) }
        else { Issue.record("Expected explicit reuse") }
        queue.complete(reuse.id, with: .reused(existing))

        let activeJob = queue.beginNext()
        let active = try #require(activeJob)
        queue.cancelPending()
        queue.cancelActive(active.id)
        #expect(queue.jobs.map(\.state) == [.reused, .cancelled, .cancelled])
        #expect(!queue.hasQueued)
        queue.retry(active.id)
        let retryJob = queue.beginNext()
        let retry = try #require(retryJob)
        if case .ask = retry.choice {} else { Issue.record("Retry must recheck duplicates") }
    }

    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/synthetic/\(name)") }

    private func source(_ folder: UUID) -> ManagedSource {
        ManagedSource(id: UUID(), folderID: folder, originalName: "Synthetic.txt", type: .txt,
                      contentHash: "synthetic", byteCount: 12, importedAt: Date(timeIntervalSince1970: 0),
                      availability: .imported)
    }
}
