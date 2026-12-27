import Foundation
import UIKit
import URLMacro
import UsageAnalytics

// The event's own names for the three sources, so the screen and what it tracks name them alike.
// Rejected: an enum of the screen's own, the same three cases under a second name.
extension DataUseSwitched.Source {
    /// The words of the switch that lets the app use the source.
    var title: String {
        switch self {
        case .calendar: "Use your calendar"
        case .health: "Use your Health data for predictions"
        case .medications: "Use your medications for predictions"
        }
    }

    /// Where the person removes the app's access to the source for good, as iOS gives an app no way
    /// to give it up itself.
    var removalWords: String {
        switch self {
        case .calendar: "To remove Headfront's access for good, turn off Calendars for Headfront in Settings."
        case .health:
            "To remove Headfront's access for good, open the Health app, tap your picture, then Apps, then Headfront."
        // Health's list of apps leaves out one that reads only medications.
        case .medications:
            """
            To remove Headfront's access for good, open Medications in the Health app, pick each one, tap Data Sources & \
            Access, then turn Headfront off.
            """
        }
    }

    /// The words of the button that opens where the access is removed.
    var removalButtonTitle: String {
        switch self {
        case .calendar: "Open Settings"
        case .health, .medications: "Open Health"
        }
    }

    /// What VoiceOver says the button that opens where the access is removed does.
    var removalButtonHint: String {
        switch self {
        case .calendar: "Opens Headfront's page in the Settings app."
        case .health, .medications: "Opens the Health app."
        }
    }

    /// The URL that opens where the access is removed: the app's page in Settings, or the Health
    /// app; nil only if UIKit's Settings URL weren't a URL.
    var removalURL: URL? {
        switch self {
        case .calendar: URL(string: UIApplication.openSettingsURLString)
        case .health, .medications: Self.healthApp
        }
    }

    /// The URL that opens the Health app, which the button opens only once it can.
    static let healthApp = #URL("x-apple-health://")

    /// The identifier tests and the smoke test find one of the source's controls by: `part` after
    /// the source's name, such as "calendarUseSwitch".
    func identifier(_ part: String) -> String {
        "\(rawValue)\(part)"
    }
}

extension Set<DataUseSwitched.Source> {
    /// The sources of these whose access iOS granted, as the sections say it, so none while each is
    /// still being checked.
    func granted(calendar: CalendarStep, health: HealthStep, medications: MedicationStep) -> Self {
        let granted: [DataUseSwitched.Source?] = [
            calendar.isInUse ? .calendar : nil, health.isInUse ? .health : nil, medications.isInUse ? .medications : nil
        ]
        return intersection(granted.compactMap { $0 })
    }
}
