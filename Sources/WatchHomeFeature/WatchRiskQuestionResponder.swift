import DependencyInjection
import Foundation
import MigraineLog
import os
import RiskQuestionModule
import UserNotifications
import WatchTransfer

// The watch's twin of the iPhone app's RiskQuestionResponder: a question the iPhone asks can show on
// the wrist, and its Yes or No may then reach the watch app's delegate rather than the iPhone's
// (MT-103). Here rather than in the app target, so the hosted watch tests drive it. Made in the app's
// init after the watch's log on disk is registered, as the answer sender resolves it as it is made;
// the notification center holds its delegate weakly, so the app keeps it.
/// The watch's notification delegate: registers the risk question's Yes and No, sends the one the
/// person taps on the wrist on to the iPhone, from the watch face too, and shows notifications while
/// the app is in front.
public final class WatchRiskQuestionResponder: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private static let logger = Logger(subsystem: "WatchHomeFeature", category: "WatchRiskQuestionResponder")
    @ConstructorInjected(Container.riskQuestionAnswerSender) private var sender: RiskQuestionAnswerSender
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock

    /// A responder that sends answers through the answer sender `Container` resolves as it is made.
    override public init() {
        super.init()
    }

    // Before the app finishes launching, as the system hands over an answer that woke the app as soon
    // as there is a delegate. The same category as the iPhone's, identifiers and all, so the actions
    // the iPhone's question names exist on the watch.
    /// Registers the risk question's category with `center` and makes this responder its delegate.
    ///
    /// - Parameter center: The notification center: the app's, `.current()`.
    public func register(on center: UNUserNotificationCenter) {
        center.setNotificationCategories([RiskQuestionCategory.notificationCategory])
        center.delegate = self
    }

    /// Sends on the answer a notification's response holds: the action the person picked and the
    /// question the notification carried. A response that answers nothing (the notification tapped
    /// or dismissed, an action of another category, a notification that asked nothing) sends
    /// nothing, and an answer that couldn't be sent is logged.
    ///
    /// - Parameters:
    ///   - actionIdentifier: The identifier of the action picked, as `UNNotificationResponse` gives it.
    ///   - userInfo: The notification's user info.
    public func answer(actionIdentifier: String, userInfo: [AnyHashable: Any]) async {
        let answer: RiskQuestionAnswer
        do {
            answer = try RiskQuestionAnswer(actionIdentifier: actionIdentifier, userInfo: userInfo, answeredAt: clock.now)
        } catch {
            return
        }
        do {
            try await sender.send(answer).execute()
        } catch is CancellationError {
            return
        } catch let error as MigraineLogError {
            Self.logger.error("An answer to a question couldn't be sent: \(String(describing: error), privacy: .public)")
        } catch let error as WatchSessionError {
            Self.logger.error("An answer to a question couldn't be sent: \(String(describing: error), privacy: .public)")
        } catch {
            // An EncodingError alone, which can carry a value of the question.
            Self.logger.error("An answer to a question couldn't be sent: \(String(describing: error), privacy: .private)")
        }
    }

    // The work awaited before returning, which is when the system may suspend an app it woke for the
    // answer.
    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await answer(actionIdentifier: response.actionIdentifier, userInfo: response.notification.request.content.userInfo)
    }

    // Shown in front too, as the iPhone's responder does: a question answered later counts for less.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
