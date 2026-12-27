import Afluent
import Foundation
import MigraineLog
import os

// A value of its own beside the other reads of a pass (HistoryReads), read like them: once, for the
// first kind whose model is fitted, with the same answer or the same cancellation for the rest. A
// pass whose models are all current reads nothing, as the answers are in the models' file, which is
// opened and decoded whole. Left out rather than failing the risk when they can't be read for now, as
// the entries alone still tell one, and then neither the model nor the risk is kept, so the next one
// reads them again. A file that can never be opened holds no answer to wait for.
/// The hours the person answered No to a question about each kind of pain, read at most once a pass.
struct NegativeAnswersRead {
    private static let logger = Logger(subsystem: "MigraineRiskService", category: "NegativeAnswersRead")
    private let store: MigraineModelStore
    private var read: Result<[PainKind.Category: [Date]], any Error>?
    /// Whether the answers were read for a fit and couldn't be for now, so that it did without them.
    private(set) var wereLeftOut = false

    /// The answers `store` keeps; nothing is read until asked for.
    init(from store: MigraineModelStore) {
        self.store = store
    }

    /// The hours by kind, or none when they can't be read.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    mutating func hours() async throws -> [PainKind.Category: [Date]] {
        if let read { return try read.get() }
        let read: Result<[PainKind.Category: [Date]], any Error>
        do {
            read = .success(try await store.negativeAnswers().execute())
        } catch is CancellationError {
            Self.logger.debug("Reading the answers to the questions was cancelled")
            read = .failure(CancellationError())
        } catch let error as MigraineModelStoreError where error.losesTheModel {
            Self.logger.notice("The answers to the questions can never be opened, so none is used: \(String(describing: error), privacy: .public)")
            read = .success([:])
        } catch {
            // A MigraineModelStoreError, payload-free, or nothing else.
            Self.logger.notice("The answers to the questions couldn't be read, so they are left out: \(String(describing: error), privacy: .public)")
            wereLeftOut = true
            read = .success([:])
        }
        self.read = read
        return try read.get()
    }
}
