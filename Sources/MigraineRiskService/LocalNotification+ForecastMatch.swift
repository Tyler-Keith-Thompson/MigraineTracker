import LocalNotificationsModule
import MigraineLog
import RiskQuestionModule

extension LocalNotification {
    // The words say what the weather looks like and how little a few episodes say, never that it
    // causes anything or what to do about it (charter N3). An identifier of its own a kind, so it
    // doesn't replace the high risk's notification still showing.
    /// The notification that the forecast looks like the days of the person's episodes of `kind`:
    /// "The forecast looks like your migraine days".
    static func forecastMatch(of kind: PainKind.Category) -> LocalNotification {
        LocalNotification(
            identifier: "forecastMatch:" + kind.notificationIdentifier,
            title: "The forecast looks like your \(kind.kind.name) days",
            body: "The weather around now looks like the days of your \(kind.kind.plural). Open Headfront to see how."
        )
    }
}
