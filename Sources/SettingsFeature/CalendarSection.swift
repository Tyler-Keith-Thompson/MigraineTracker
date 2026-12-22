import Afluent
import CalendarService
import DesignSystem
import os
import SwiftUI

/// The settings screen's offer to read how busy the person's calendar is: a heading, one line on
/// why and what is read, and a large button that asks, or the answer once given.
///
/// The system asks only when the person taps "Use your calendar". Once they allow it, the section
/// says the app uses it; once they refuse, where to turn it on; when a restriction on the device
/// forbids it, that a restriction turned it off. The app works the same either way.
struct CalendarSection: View {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "CalendarSection")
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
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Your calendar")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("""
                Headfront can learn whether busy days come before your pain. \
                It reads only how busy each day is, on this \(deviceName), and never what's on it.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            answer
        }
        // Asking starts from the step, so the button is drawn as pressed before the system's
        // question shows, and leaving the settings mid-question stops waiting for the answer.
        .task(id: step) {
            await ask(from: step)
        }
    }

    /// Asks for the calendar when `step` says the person tapped to, and shows their answer.
    private func ask(from step: CalendarStep) async {
        guard step == .asking else { return }
        let access: CalendarAccess
        do {
            access = try await calendarService.requestAccess().execute()
        } catch {
            // Only cancellation is thrown: the settings went away mid-question.
            Self.logger.debug("Asking for the calendar was cancelled")
            return
        }
        guard !Task.isCancelled else { return }
        self.step = CalendarStep(access)
    }

    @ViewBuilder private var answer: some View {
        switch step {
        case .undecided, .asking:
            Button { step = .asking } label: {
                Text("Use your calendar")
                    .font(.title2Bold)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: rowHeight)
            }
            .buttonStyle(.bordered)
            .tint(Color.textPrimary)
            // Once asked, until the person answers the system's question.
            .disabled(step == .asking)
            .accessibilityLabel("Use your calendar")
            .accessibilityHint("Asks to read how busy each day of your calendar is.")
            .accessibilityIdentifier("useCalendar")
        case .allowed:
            Text("Headfront uses how busy each day of your calendar is.")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("calendarAnswer")
        case .refused:
            Text("Calendar access is off. You can turn it on in the Settings app, under Headfront.")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("calendarAnswer")
        case .restricted:
            Text("Calendar access is turned off by a restriction on this \(deviceName), such as Screen Time.")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("calendarAnswer")
        }
    }
}

/// Where the calendar section stands: what the person has answered, or that the question is up.
enum CalendarStep: Hashable {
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
}
