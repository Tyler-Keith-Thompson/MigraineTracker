import DependencyInjection
import Foundation
import MigraineLog
import MigraineRiskService
import os
import RiskQuestionModule
import UserNotifications

// Made in the app's init after the stores on disk are registered: the handler resolves them as it is
// made. The notification center holds its delegate weakly, so the app keeps it.
/// The notification center's delegate: hands the person's Yes or No to a risk question to the
/// answer handler, from the lock screen too, and shows notifications while the app is in front.
final class RiskQuestionResponder: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private static let logger = Logger(subsystem: "MigraineTrackerApp", category: "RiskQuestionResponder")
    @ConstructorInjected(Container.riskQuestionAnswerHandler) private var handler: RiskQuestionAnswerHandler
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock

    // The work awaited before returning, which is when the system may suspend an app it woke for
    // the answer.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let answer: RiskQuestionAnswer
        do {
            answer = try RiskQuestionAnswer(
                actionIdentifier: response.actionIdentifier,
                userInfo: response.notification.request.content.userInfo,
                answeredAt: clock.now
            )
        } catch {
            // The notification tapped or dismissed, or one that asked nothing: no answer.
            return
        }
        do {
            try await handler.handle(answer).execute()
        } catch {
            // A MigraineLogError or MigraineModelStoreError, payload-free, or a cancellation.
            Self.logger.error("An answer to a question couldn't be kept: \(String(describing: error), privacy: .public)")
        }
    }

    // Shown in front too, as a question answered later counts for less.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
