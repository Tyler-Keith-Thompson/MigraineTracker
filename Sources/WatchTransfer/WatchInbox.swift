import DependencyInjection
import Foundation
import Mockable
import os
import RiskQuestionModule

/// The iPhone's one reader of what the watch sends: each delivery goes to the receiver for what it
/// holds.
@Mockable
public protocol WatchInbox: Sendable {
    /// Activates the watch session, then hands each user info the watch sends to the receiver for
    /// it, one at a time and in the order it arrived, until the session's deliveries end: a batch of
    /// readings to ``PressureReadingReceiver``, hours of movement to
    /// ``MovementHourReceiver``, an answer to a question about the risk to the
    /// ``/RiskQuestionModule/RiskQuestionAnswerHandler`` the app registers
    /// (`Container.watchRiskQuestionAnswerHandler`), as a No tapped on the iPhone is, anything else
    /// to ``MigraineReceiver``.
    ///
    /// User info with a batch's or an answer's key that doesn't hold one is dropped, after it is
    /// logged, and so is an answer the handler couldn't keep.
    ///
    /// Call it once, as the app launches; it returns only when the session's deliveries end.
    func run() async
}

// One reader, as the session's deliveries can have only one, routing by the key each kind of user
// info holds; a migraine and a receipt have keys of their own, so whatever isn't a batch of either
// kind or an answer goes to the migraine receiver, which drops what holds no migraine. An answer the
// handler couldn't keep is dropped rather than asked for again: the watch can't tell, as no receipt
// goes back, and a lost No costs the model one hour of training. One delivery at a time, so two copies of a
// migraine that arrive together can't both find the log without it (MigraineReceiver).
struct _WatchInbox: WatchInbox {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "WatchInbox")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.migraineReceiver) private var migraines: MigraineReceiver
    @ConstructorInjected(Container.pressureReadingReceiver) private var readings: PressureReadingReceiver
    @ConstructorInjected(Container.movementHourReceiver) private var movements: MovementHourReceiver
    @ConstructorInjected(Container.watchRiskQuestionAnswerHandler) private var answers: RiskQuestionAnswerHandler

    func run() async {
        session.activate()
        for await userInfo in session.receivedUserInfo {
            if PressureReadingBatch.isBatch(userInfo) {
                await receiveReadings(userInfo)
            } else if MovementHourBatch.isBatch(userInfo) {
                await receiveMovement(userInfo)
            } else if RiskQuestionAnswer.isAnswer(userInfo) {
                await receiveAnswer(userInfo)
            } else {
                await migraines.receive(userInfo)
            }
        }
    }

    /// Hands the batch `userInfo` holds to the readings receiver, or drops it when it holds none.
    private func receiveReadings(_ userInfo: [String: Data]) async {
        do {
            await readings.receive(try PressureReadingBatch(userInfo: userInfo))
        } catch {
            // Nothing of what arrived is logged: it may hold readings.
            Self.logger.error("Dropped readings from the watch that don't read as a batch")
        }
    }

    /// Hands the hours `userInfo` holds to the movement receiver, or drops them when it holds none.
    private func receiveMovement(_ userInfo: [String: Data]) async {
        do {
            await movements.receive(try MovementHourBatch(userInfo: userInfo))
        } catch {
            // Nothing of what arrived is logged: it may hold what the watch recorded.
            Self.logger.error("Dropped records from the watch that don't read as a batch")
        }
    }

    /// Hands the answer `userInfo` holds to the answer handler, or drops it when it holds none.
    private func receiveAnswer(_ userInfo: [String: Data]) async {
        let answer: RiskQuestionAnswer
        do {
            answer = try RiskQuestionAnswer(userInfo: userInfo)
        } catch {
            // Nothing of what arrived is logged: it may hold the question's kind.
            Self.logger.error("Dropped an answer from the watch that doesn't read as one")
            return
        }
        do {
            try await answers.handle(answer).execute()
        } catch is CancellationError {
            return
        } catch {
            // The handler's errors are payload-free: they name the failure and carry nothing the
            // person recorded.
            Self.logger.error("An answer from the watch couldn't be kept: \(String(describing: error), privacy: .public)")
        }
    }
}

extension Container {
    // Unique: the inbox holds nothing of its own; the session and the receivers it hands to are
    // resolved as it is made.
    /// The iPhone's one reader of what the watch sends.
    public static let watchInbox = Factory { _WatchInbox() as WatchInbox }
}
