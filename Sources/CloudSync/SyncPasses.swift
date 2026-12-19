import Afluent
import Synchronization

// A class: it holds the queue, the passes in flight and the last status, which every copy of the
// sync shares. The passes in flight are behind a Mutex rather than in an actor: each call takes the
// lock for a dictionary write, and off cancels them from a synchronous stretch before it waits.
// The queue's jobs run in the queue's own task, which no caller's cancellation reaches, so each pass
// is built as work before it is queued: a pass is cancelled from its caller's cancellation handler,
// as key sharing's are, and a change isn't, so leaving Settings mid-change can't keep off from
// taking effect.
/// The sync's passes and changes, run one at a time, and where the last one left syncing.
final class SyncPasses: Sendable {
    private let queue = SerialTaskQueue()
    private let inFlight = Mutex(InFlight())
    private let latest = Mutex<SyncStatus?>(nil)
    private let updates = PassthroughSubject<SyncStatus>()

    /// Where the last pass or change that ended left syncing, or nil before one ended.
    var status: SyncStatus? {
        latest.withLock { $0 }
    }

    // The subscription is made here, so it holds every status from this call on, and read in the
    // reader's own task as it asks for each, so the reader's cancellation ends the read.
    /// Each status from this call on, as its pass or change ends.
    func statusUpdates() -> AsyncStream<SyncStatus> {
        let subscription = updates.makeSubscription()
        return AsyncStream(unfolding: { try? await subscription.next() })
    }

    /// Runs `body` in its turn and waits for it; cancelling the caller cancels it, waiting or
    /// running.
    ///
    /// - Throws: What `body` throws, or `CancellationError` when cancelled.
    func run(_ body: @escaping @Sendable () async throws -> SyncStatus) async throws -> SyncStatus {
        let work = ended(body)
        let id = track(work)
        defer { untrack(id) }
        return try await withTaskCancellationHandler {
            try await queue.enqueue { try await work.execute() }
        } onCancel: {
            work.cancel()
        }
    }

    /// Queues `body` to run in its turn whatever becomes of the caller, which waits for it until
    /// cancelled; with `stoppingTheOthers`, every pass and change queued or running before it is
    /// cancelled at once.
    ///
    /// - Throws: What `body` throws, or `CancellationError` when the caller was cancelled or a
    ///   later change stopped this one.
    func change(stoppingTheOthers: Bool, _ body: @escaping @Sendable () async throws -> SyncStatus) async throws -> SyncStatus {
        let work = ended(body)
        let result = SingleValueSubject<SyncStatus>()
        let id = track(work)
        queue.enqueueWithoutWaiting { [self] in
            defer { untrack(id) }
            // Sent with try?: a caller that stopped waiting has completed the subject already.
            do {
                let status = try await work.execute()
                try? result.send(status)
            } catch {
                try? result.send(error: error)
            }
        }
        // After it is queued, so a pass queued meanwhile is behind it and finds syncing off.
        if stoppingTheOthers {
            cancelAll(but: id)
        }
        return try await result.execute()
    }

    /// `body` as work that keeps where it left syncing as the last status, and tells it.
    private func ended(_ body: @escaping @Sendable () async throws -> SyncStatus) -> DeferredTask<SyncStatus> {
        DeferredTask { [self] in
            let status = try await body()
            latest.withLock { $0 = status }
            updates.send(status)
            return status
        }
    }

    private func track(_ work: DeferredTask<SyncStatus>) -> Int {
        inFlight.withLock { inFlight in
            let id = inFlight.next
            inFlight.next += 1
            inFlight.works[id] = work
            return id
        }
    }

    private func untrack(_ id: Int) {
        inFlight.withLock { _ = $0.works.removeValue(forKey: id) }
    }

    // Cancelled outside the lock: a cancellation runs the work's handlers inline.
    private func cancelAll(but kept: Int) {
        let others = inFlight.withLock { inFlight in
            inFlight.works.filter { $0.key != kept }.map(\.value)
        }
        others.forEach { $0.cancel() }
    }
}

/// The passes and changes queued or running, each by the number it was given.
private struct InFlight {
    var next = 0
    var works: [Int: DeferredTask<SyncStatus>] = [:]
}
