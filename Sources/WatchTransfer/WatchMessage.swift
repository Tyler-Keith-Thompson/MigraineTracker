import Foundation
import Synchronization

// A class, so the answer the other device waits for goes out as the message is released when nothing
// else answered it: WatchConnectivity keeps that device waiting for its own time limit otherwise.
/// A message the other device sent and waits for an answer to.
///
/// It is answered exactly once: the first ``reply(_:)`` goes, any later one does nothing, and one
/// released without an answer is answered with an empty one.
public final class WatchMessage: Sendable {
    /// What the other device sent.
    public let contents: [String: Data]
    /// What sends the answer, until it is sent.
    private let answer: Mutex<(@Sendable ([String: Data]) -> Void)?>

    /// A message holding `contents`, whose answer `answer` sends.
    ///
    /// - Parameters:
    ///   - contents: What the other device sent.
    ///   - answer: Sends the answer; called once.
    public init(contents: [String: Data], answer: @escaping @Sendable ([String: Data]) -> Void) {
        self.contents = contents
        self.answer = Mutex(answer)
    }

    deinit {
        reply([:])
    }

    /// Answers the message with `reply`, unless it was answered already.
    ///
    /// - Parameter reply: The answer; empty when there is none to give.
    public func reply(_ reply: [String: Data]) {
        let answer = answer.withLock { answer in
            defer { answer = nil }
            return answer
        }
        answer?(reply)
    }
}
