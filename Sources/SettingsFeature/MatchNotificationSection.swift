import DesignSystem
import LocalNotificationsModule
import MigraineLog
import MigraineRiskService
import os
import SwiftUI

/// The Notifications page's switch for a notification when the forecast looks like the days of the
/// person's own episodes: one line on what it does, a large row that turns it on and off, and where
/// it stands in plain words.
///
/// It is off until the person turns it on. Turning it on asks the system to let Headfront send
/// notifications, the first time with the system's question; once allowed, a notification goes out
/// at most once a day for each kind of pain the person logs, when the weather comes to look like the
/// days of that kind's episodes. Once the person has answered, VoiceOver says where it stands in the
/// same words, where to allow notifications when they are refused among them.
struct MatchNotificationSection: View {
    /// Where the switch stands, the settings' own.
    @Binding var step: MatchNotificationStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The preference the switch turns on and off.
    let preference: MatchNotificationPreference
    /// The kind of pain the person logs most, which the row names.
    let mainKind: PainKind
    // Given by SettingsView rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Headfront compares the weather around now with the days around your own entries.")
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
            SwitchRow(
                title: "Tell me when the forecast looks like my \(mainKind.category.kind.name) days",
                isOn: step.isOn,
                identifier: "matchNotificationSwitch"
            ) {
                if step.isOn {
                    preference.turnOff()
                    step = .off
                } else {
                    step = .asking
                }
            }
            // While the system asks: the row answers once the person has.
            .disabled(step == .asking)
            InlineNote(step.words(deviceName: deviceName))
                .leadingReadableWidth()
                .accessibilityIdentifier("matchNotificationStatus")
            // Why it is off until turned on, and why a high risk asks rather than warns.
            InlineNote("A forecast can bring on \(mainKind.category.kind.withArticle) for some people.")
                .leadingReadableWidth()
                .accessibilityIdentifier("matchNotificationCaution")
        }
    }
}

/// Where the forecast notification's switch stands.
enum MatchNotificationStep: SettingsStep {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "MatchNotificationStep")

    /// Off: no notification goes out.
    case off
    /// Turned on, while the system asks to allow notifications.
    case asking
    /// On, and notifications are allowed.
    case on
    /// On, but the person refused notifications, or the system couldn't tell.
    case refused

    // On at launch reads as on: the permission is the system's, and the notification checks it each
    // time it would go out.
    /// Where the section starts: on when the person turned it on, off otherwise.
    init(isOn: Bool) {
        self = isOn ? .on : .off
    }

    /// Whether the row shows on.
    var isOn: Bool {
        self != .off
    }

    // SettingsView runs it from the step, on the whole screen rather than the page, so the row is
    // drawn on before the system's question shows.
    /// Turns the notification on and asks to allow notifications when the person turned it on, and
    /// returns where it stands once they answer; nil when there is nothing to do or the wait was
    /// cancelled.
    ///
    /// - Parameter preference: The preference the switch turns on.
    /// - Returns: The step after this one, or nil.
    func outcome(preference: MatchNotificationPreference) async -> MatchNotificationStep? {
        guard self == .asking else { return nil }
        let permission: NotificationPermission
        do {
            permission = try await preference.turnOn().execute()
        } catch {
            // Only cancellation is thrown: the settings went away meanwhile, and the pick is kept.
            Self.logger.debug("Asking for notifications was cancelled")
            return nil
        }
        guard !Task.isCancelled else { return nil }
        return permission == .allowed ? .on : .refused
    }

    /// Only the person's tap asks for notifications; the other steps wait on nothing.
    func announces(_ next: MatchNotificationStep) -> Bool {
        self == .asking
    }

    /// Where it stands in words, naming the device whose Settings allow notifications.
    func words(deviceName: String) -> String {
        switch self {
        case .off: "Off. No notification goes out."
        case .asking: "Asking to send notifications…"
        case .on: "On. Once a day at most for each kind of pain you log."
        case .refused: "On, but notifications are off for Headfront. Turn them on in your \(deviceName)'s Settings to get these."
        }
    }
}
