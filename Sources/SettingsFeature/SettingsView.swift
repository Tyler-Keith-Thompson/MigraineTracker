import CalendarService
import CloudSync
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigraineRiskService
import OnboardingFeature
import PressureUnits
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

/// The settings screen: the unit every pressure in the app shows in and the unit every temperature
/// shows in, each picked from two large rows, the person's main kind of pain, picked from a large row
/// for each kind, the offer to read how busy the person's calendar is, the offer to learn from their
/// Health data and the doses of their medications, the switch that syncs the log
/// and history with the person's other devices, two large buttons, one that shows the onboarding
/// again and one that lists the studies it cites, and last the credit for the weather and air
/// quality data, with a link to each source and to their licence.
///
/// The row for each of the person's units is marked with a checkmark, a fill and VoiceOver's
/// "selected". Tapping the other row picks it, and the pick is kept for later launches. Until the
/// person picks a temperature unit, the one of their region is marked. The onboarding and the
/// sources show in the screen's place, and finishing or skipping the one, or Back on the other,
/// returns to the settings.
///
/// The main kind is what the large button on Home, and the watch's, logs with one tap: Migraine
/// until the person picks another of Migraine, Headache, Joint pain, Back pain and Other. Other asks
/// for a short name in a text field under it, and is picked once "Use this name" takes the name.
///
/// "Use your calendar" asks the person, with the system's question, to let the app read how busy
/// each day of their calendar is; the section then says whether it does.
///
/// "Use your Health data for predictions" asks the person, with HealthKit's sheet, to let the app read
/// their sleep, heart, activity, vitals, cycle, food and drinks, mind and symptoms, each kind allowed
/// or refused on its own; the section then says Headfront uses what they share, as HealthKit never
/// says which.
///
/// "Use your medications for predictions" shows HealthKit's sheet of the person's medications, where
/// they pick which ones the app may read the doses of; the section then says how many they share,
/// and "Change which medications" shows the sheet again.
///
/// "Tell me when the forecast looks like my migraine days" is a switch, off until the person turns it
/// on, which then asks to allow notifications; a notification goes out at most once a day for each
/// kind of pain they log, when the weather comes to look like that kind's days.
///
/// "Sync with your other devices" is a switch, on until the person turns it off, over where syncing
/// stands in words, which follow each pass that ends while the screen shows.
///
/// "Share how you use Headfront" is a switch for usage analytics, off until the person turns it
/// on. Each unit picked and each flip of the sync switch is tracked through the environment's
/// tracker, which records it only while that switch is on.
public struct SettingsView: View {
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.calendarService) private var calendarService: CalendarService
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.deviceSync) private var deviceSync: DeviceSync
    @ConstructorInjected(Container.analyticsClient) private var analytics: AnalyticsClient
    @ConstructorInjected(Container.matchNotificationPreference) private var matchNotification: MatchNotificationPreference
    @Environment(\.tracker) private var tracker
    // SwiftUI builds the onboarding from `body`, outside any container, so it resolves its
    // services in the one this view was made in.
    private let container = Container.current
    @State private var state = ViewState.settings
    // The preferences aren't observable, so the screen keeps the units it shows and writes each
    // pick through to its preference.
    @State private var unit: PressureUnit
    @State private var temperatureUnit: TemperatureUnit
    @State private var mainKind: PainKind
    // Apart from `state`: the name is asked for under the rows while the settings show, so it is a
    // state of that one case alone.
    @State private var naming = Naming.closed
    // The name typed for another kind, which starts as the one picked before, if any.
    @State private var otherName: String
    // Apart from `state` too: the calendar's answer shows within the settings. Here rather than in
    // the section, whose own state ViewInspector can't read.
    @State private var calendarStep: CalendarStep
    @State private var healthStep = HealthStep.checking // Health's, here for the same reason.
    @State private var medicationStep = MedicationStep.checking // The medications', here for the same reason.
    @State private var syncStep: SyncStep // The sync's, here for the same reason.
    @State private var analyticsGranted: Bool // Usage analytics', here for the same reason.
    @State private var matchStep: MatchNotificationStep // The forecast notification's, here for the same reason.
    // The gaps and the rows' height grow with the text; the side margin stays fixed, since a
    // margin that grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .title2) private var rowPadding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Read here and handed to the sections that write it, rather than read again in a child view,
    // which ViewInspector builds outside SwiftUI and can leave at the simulator's value.
    @Environment(\.deviceName) private var deviceName
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving the pressure and temperature unit preferences, the main kind
    /// preference, the calendar service, the Health service, the device sync, the usage analytics
    /// and the forecast notification's preference from the current container.
    public init() {
        // Through the macros' stored resolvers, since `unitPreference` is a computed property of
        // self, which can't be read until every stored property, `_unit` included, has a value.
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
        _temperatureUnit = State(initialValue: _temperaturePreference.wrappedValue.unit)
        let kind = _kindPreference.wrappedValue.kind
        _mainKind = State(initialValue: kind)
        _otherName = State(initialValue: kind.otherName ?? "")
        _calendarStep = State(initialValue: CalendarStep(_calendarService.wrappedValue.access))
        _syncStep = State(initialValue: SyncStep(_deviceSync.wrappedValue.status))
        _analyticsGranted = State(initialValue: _analytics.wrappedValue.isGranted)
        _matchStep = State(initialValue: MatchNotificationStep(isOn: _matchNotification.wrappedValue.isOn))
    }

    public var body: some View {
        // One container for every state, so the inspection hook stays attached as the state changes.
        ZStack {
            content
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .settings:
            settings
        case .onboarding:
            withContainer(container) {
                // The onboarding can turn usage analytics on, so the switch reads it again.
                OnboardingView {
                    analyticsGranted = analytics.isGranted
                    state = .settings
                }
            }
        case .sources:
            SourcesView { state = .settings }
        }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text("Settings")
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text("Pressure unit")
                        .font(.titleBold)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(PressureUnit.allCases, id: \.self) { option in
                        row("\(option.name) (\(option.dimension.symbol))", label: option.name, isSelected: option == unit) {
                            unit = option
                            unitPreference.setUnit(option)
                            tracker.track(PressureUnitPicked(unit: PressureUnitPicked.Unit(option)))
                        }
                    }
                }

                // Beside the pressure's, as the history screen shows both.
                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text("Temperature unit")
                        .font(.titleBold)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(TemperatureUnit.allCases, id: \.self) { option in
                        row("\(option.name) (\(option.dimension.symbol))", label: option.name, isSelected: option == temperatureUnit) {
                            temperatureUnit = option
                            temperaturePreference.setUnit(option)
                            tracker.track(TemperatureUnitPicked(unit: TemperatureUnitPicked.Unit(option)))
                        }
                    }
                }

                mainKindSection

                // After the main kind, as both shape what the app learns, and before its own pages.
                CalendarSection(step: $calendarStep, calendarService: calendarService, deviceName: deviceName)
                // Beside the calendar, as both are what the app may learn from beyond the weather.
                HealthSection(step: $healthStep, healthService: healthService, deviceName: deviceName)
                // Under Health, as the doses come from it, through a sheet of their own.
                MedicationSection(step: $medicationStep, healthService: healthService)
                // After what the predictions learn from, as it tells of what they find.
                MatchNotificationSection(step: $matchStep, preference: matchNotification, mainKind: mainKind, deviceName: deviceName)
                // After the calendar, as both say what the app reads and where it goes.
                SyncSection(step: $syncStep, deviceSync: deviceSync, deviceName: deviceName)
                // Last of the switches, as it is the one that serves Headfront rather than the person.
                AnalyticsSection(granted: $analyticsGranted, analytics: analytics, deviceName: deviceName)

                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text("About Headfront")
                        .font(.titleBold)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    aboutButton("How Headfront works", hint: "Shows the introduction again.") {
                        state = .onboarding
                    }
                    aboutButton("Sources", hint: "Lists the studies Headfront's figures come from.") {
                        state = .sources
                    }
                }

                // Last, as a credit is: the weather's and the air's licence asks that it be shown.
                DataSourcesSection()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // One column of rows on an iPad too, held to the width a line reads well at.
            .readableContentWidth()
            .padding(margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle("Settings")
        }
    }

    // After the units, which every screen shows, and before the app's own pages.
    private var mainKindSection: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Your main kind of pain")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("The large button on Home and on your watch logs it with one tap.")
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(MainKindOption.allCases, id: \.self) { option in
                let title = option == .other ? mainKind.otherName.map { "Other: \($0)" } ?? "Other" : option.title
                row(title, label: title, isSelected: option.holds(mainKind)) {
                    guard let kind = option.kind(keeping: mainKind) else {
                        naming = .open(problem: nil)
                        return
                    }
                    naming = .closed
                    pick(kind)
                }
            }
            if case .open(let problem) = naming {
                otherNameField(problem)
            }
        }
    }

    private func otherNameField(_ problem: InvalidPainName?) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return VStack(alignment: .leading, spacing: rowSpacing) {
            TextField("Like sinus pain", text: $otherName)
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .padding(rowPadding)
                .frame(minHeight: rowHeight)
                .overlay { shape.strokeBorder(Color.textSecondary, lineWidth: 2) }
                .submitLabel(.done)
                .onSubmit(useOtherName)
                .accessibilityLabel("Name of your main kind of pain")
                .accessibilityIdentifier("mainKindName")
            if let problem {
                Text(problem.words)
                    .font(.title2Regular)
                    .foregroundStyle(Color.actionDestructive)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mainKindNameProblem")
            }
            aboutButton("Use this name", hint: "Makes this your main kind of pain.", action: useOtherName)
        }
    }

    /// Picks another kind under the name typed, or says why the name won't do.
    private func useOtherName() {
        do throws(InvalidPainName) {
            let name = try PainName(otherName)
            otherName = name.description
            naming = .closed
            pick(.other(name: name))
        } catch {
            naming = .open(problem: error)
            AccessibilityNotification.Announcement(error.words).post()
        }
    }

    /// Shows `kind` as the main kind and keeps it.
    private func pick(_ kind: PainKind) {
        mainKind = kind
        kindPreference.setKind(kind)
    }

    // Full width and as tall as a unit row, like the onboarding's own buttons.
    private func aboutButton(_ title: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: rowHeight)
        }
        .buttonStyle(.bordered)
        .tint(Color.textPrimary)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    // The whole row is the button, full width and at least 64 points tall, so it is easy to hit.
    // The chosen one differs by more than its color: a filled checkmark, bold text and a fill.
    /// The row that shows `title`, which VoiceOver reads as `label`, and which `pick` picks.
    private func row(_ title: String, label: String, isSelected: Bool, pick: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: pick) {
            rowLayout {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.titleBold)
                    .accessibilityHidden(true)
                Text(title)
                    .font(isSelected ? .title2Bold : .title2Regular)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(rowPadding)
            .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
            .foregroundStyle(isSelected ? Color.selectedContent : Color.textPrimary)
            .background {
                if isSelected {
                    shape.fill(Color.selectedFill)
                }
            }
            .overlay {
                shape.strokeBorder(isSelected ? Color.selectedContent : Color.textSecondary, lineWidth: 2)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // A unit's name alone: VoiceOver would spell the symbol out letter by letter.
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // The checkmark beside the name, or above it at the accessibility sizes, where beside it would
    // squeeze the name into a narrow column and break its words.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(spacing: rowSpacing))
    }
}

extension SettingsView {
    /// What the screen shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        /// The unit rows and the buttons under them.
        case settings
        /// The onboarding, shown again.
        case onboarding
        /// The studies the onboarding cites.
        case sources
    }

    /// Whether the name of another kind is being asked for.
    private enum Naming: Equatable {
        /// It isn't.
        case closed
        /// It is, with why the last name tried won't do, if it didn't.
        case open(problem: InvalidPainName?)
    }
}

extension PainKind {
    /// The name the person gave another kind of pain, or nil for a kind of the app's.
    fileprivate var otherName: String? {
        guard case .other(let name) = self else { return nil }
        return name.description
    }
}

// Home says the same of a name for another kind, in its own words: a few lines repeated rather than
// a module both screens would depend on for them.
extension InvalidPainName {
    /// What the screen says of a name that won't do.
    fileprivate var words: String {
        switch self {
        case .empty: "Type a name first."
        case .tooLong: "That name is too long. Try a shorter one."
        }
    }
}
