import LocalNotificationsModule
import MigraineLog

extension LocalNotification {
    // It names the kind asked about, so the person knows what to log, and says where: the app's first
    // screen logs a kind as starting now, so one from the night goes in History, which takes its time.
    // The watch sends them to the iPhone, as the watch's own log is what just failed. An identifier of
    // its own a kind, so it never replaces a question still showing, and a second failure replaces the
    // first.
    /// The notification that a Yes to `question`, answered on `device`, wasn't saved: "Your migraine
    /// wasn't saved" over "Open Headfront to log it.", or what to do for a question about the night
    /// or one answered on the watch.
    package static func unsavedYes(to question: RiskQuestion, answeredOn device: RiskQuestionAnswer.Device) -> LocalNotification {
        let app = switch device {
        case .iPhone: "Headfront"
        case .watch: "Headfront on your iPhone"
        }
        let body = switch question.moment {
        case .now: "Open \(app) to log it."
        case .overnight: "Open \(app) and add it in History."
        }
        return LocalNotification(
            identifier: "unsavedYes:" + question.kind.notificationIdentifier,
            title: "Your \(question.kind.kind.name) wasn't saved",
            body: body
        )
    }
}
