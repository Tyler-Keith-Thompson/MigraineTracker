import Afluent
import CalendarService
import DesignSystem
import os
import SwiftUI
import UsageAnalytics

/// The settings screen's offer to read how busy the person's calendar is: a heading, one line on
/// why and what is read, and a large button that asks, or the answer once given.
///
/// The system asks only when the person taps "Use your calendar". Once they allow it, the section
/// shows a switch of the app's own, on until they turn it off, with whether the app uses the
/// calendar and where to remove its access for good in the Settings app, as iOS gives an app no way
/// to give it up; once they refuse, where to turn it on; when a restriction on the device forbids
/// it, that a restriction turned it off. VoiceOver says the answer in the same words, and again when the
/// switch turned back on finds the access gone. The app works the same either way.
struct CalendarSection: View {
    /// Where the person's answer stands, the settings' own.
    @Binding var step: CalendarStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The service that asks for the calendar.
    let calendarService: CalendarService
    // Given by SettingsView rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    /// The app's own switch for the calendar, which shows once the person allowed it.
    let use: DataUseSwitch
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading("Your calendar")
            Text("""
                Headfront can learn whether busy days come before your pain. \
                It reads only how busy each day is, on this \(deviceName), and never what's on it.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
            answer
        }
    }

    @ViewBuilder private var answer: some View {
        switch step {
        case .undecided, .asking:
            Button { step = .asking } label: {
                Text("Use your calendar")
            }
            .buttonStyle(.compact)
            .tint(Color.front)
            // Once asked, until the person answers the system's question.
            .disabled(step == .asking)
            .accessibilityLabel("Use your calendar")
            .accessibilityHint("Asks to read how busy each day of your calendar is.")
            .accessibilityIdentifier("useCalendar")
        case .allowed:
            DataUseControls(source: .calendar, use: use) {
                words
            }
        case .refused, .restricted:
            words
        }
    }

    @ViewBuilder private var words: some View {
        if let words = step.words(deviceName: deviceName, isOn: use.isOn) {
            InlineNote(words)
                .leadingReadableWidth()
                .accessibilityIdentifier("calendarAnswer")
        }
    }
}

/// Where the calendar section stands: what the person has answered, or that the question is up.
enum CalendarStep: SettingsStep {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "CalendarStep")

    /// The person hasn't been asked: the section offers to ask.
    case undecided
    /// The system's question is showing.
    case asking
    /// The person lets the app read their calendar.
    case allowed
    /// The person refused.
    case refused
    /// A restriction on the device, such as Screen Time, forbids it.
    case restricted

    /// Where the section stands once the calendar's access is `access`.
    init(_ access: CalendarAccess) {
        switch access {
        case .notDetermined: self = .undecided
        case .allowed: self = .allowed
        case .refused: self = .refused
        case .restricted: self = .restricted
        }
    }

    // SettingsView runs it from the step, on the whole screen rather than the page, so the button is
    // drawn as pressed before the system's question shows, going back to the list doesn't stop the
    // wait, and leaving the settings does.
    /// Asks for the calendar when the person tapped to, and returns where the section stands once
    /// they answer; nil when there is nothing to do or the wait was cancelled.
    ///
    /// - Parameter calendarService: The service that asks.
    /// - Returns: The step after this one, or nil.
    func outcome(calendarService: CalendarService) async -> CalendarStep? {
        guard self == .asking else { return nil }
        let access: CalendarAccess
        do {
            access = try await calendarService.requestAccess().execute()
        } catch {
            // Only cancellation is thrown: the settings went away mid-question.
            Self.logger.debug("Asking for the calendar was cancelled")
            return nil
        }
        guard !Task.isCancelled else { return nil }
        return CalendarStep(access)
    }

    /// Only the person's tap asks for the calendar; the other steps wait on nothing.
    func announces(_ next: CalendarStep) -> Bool {
        self == .asking
    }

    /// What the section says of the answer, or nil while it offers to ask or asks.
    ///
    /// - Parameters:
    ///   - deviceName: What the words call this device, "iPhone" or "iPad".
    ///   - isOn: Whether the app's own switch for the calendar is on.
    func words(deviceName: String, isOn: Bool) -> String? {
        switch self {
        case .undecided, .asking: nil
        case .allowed: isOn ? "Headfront uses how busy each day of your calendar is." : "Off. Headfront doesn't read your calendar."
        case .refused: "Calendar access is off. You can turn it on in the Settings app, under Headfront."
        case .restricted: "Calendar access is turned off by a restriction on this \(deviceName), such as Screen Time."
        }
    }

    /// Whether the person lets the app read their calendar.
    var isInUse: Bool {
        self == .allowed
    }
}
