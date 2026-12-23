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
import UsageAnalytics

/// The settings screen: a short list of rows under its title, each the name of a page, the setting's
/// value now in muted words trailing it ("inHg · °F", "Migraine", "Health on", "Off") and a chevron,
/// parted by hairlines, each pushing its page: Units, Your main kind of pain, Data and permissions,
/// Notifications, Sync, Help improve Headfront, and About and sources.
///
/// Units holds the unit every pressure in the app shows in and the unit every temperature shows in,
/// each picked from two large choices. The choice of each is marked with bold words, a fill, a
/// thicker outline and VoiceOver's "selected". Tapping the other choice picks it, and the pick is
/// kept for later launches. Until the person picks a temperature unit, the one of their region is
/// marked.
///
/// "Your main kind of pain" is what the large button on Home, and the watch's, logs with one tap:
/// Migraine until the person picks another of Migraine, Headache, Joint pain, Back pain and Other.
/// Other asks for a short name in a text field under it, and is picked once "Use this name" takes
/// the name.
///
/// Data and permissions holds "Use your calendar", which asks the person, with the system's
/// question, to let the app read how busy each day of their calendar is, then says whether it does;
/// "Use your Health data for predictions", which asks with HealthKit's sheet to read their sleep,
/// heart, activity, vitals, cycle, food and drinks, mind and symptoms, each kind allowed or refused
/// on its own, then says Headfront uses what they share, as HealthKit never says which; and "Use
/// your medications for predictions", which shows HealthKit's sheet of their medications to pick
/// which ones the app may read the doses of, then says how many they share, with "Change which
/// medications".
///
/// Notifications holds "Tell me when the forecast looks like my migraine days", a switch, off until
/// the person turns it on, which then asks to allow notifications; a notification goes out at most
/// once a day for each kind of pain they log, when the weather comes to look like that kind's days.
///
/// Sync holds "Sync with your other devices", a switch, on until the person turns it off, over
/// where syncing stands in words, which follow each pass that ends while the settings show.
///
/// "Help improve Headfront" holds "Share how you use Headfront", a switch for usage analytics, off
/// until the person turns it on. Each unit picked and each flip of the sync switch is tracked
/// through the environment's tracker, which records it only while that switch is on.
///
/// About and sources holds two buttons, one that shows the onboarding again and one that lists the
/// studies it cites, each in the screen's place until it is finished, skipped or left with Back,
/// and the credit for the weather and air quality data, with a link to each source and to their
/// licence.
///
/// What each page asks runs on the screen rather than the page, so going back to the list mid-way
/// doesn't stop it, and the list's values follow it.
public struct SettingsView: View {
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.calendarService) private var calendarService: CalendarService
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.deviceSync) private var deviceSync: DeviceSync
    @ConstructorInjected(Container.analyticsClient) private var analytics: AnalyticsClient
    @ConstructorInjected(Container.matchNotificationPreference) private var matchNotification: MatchNotificationPreference
    // SwiftUI builds the onboarding from `body`, outside any container, so it resolves its
    // services in the one this view was made in.
    private let container = Container.current
    @State private var state = ViewState.settings
    // The page pushed over the list, if any; kept while the onboarding or the sources show in the
    // screen's place, so the person comes back to the page they left.
    @State private var page: SettingsPage?
    // The preferences aren't observable, so the screen keeps the units it shows and writes each
    // pick through to its preference.
    @State private var unit: PressureUnit
    @State private var temperatureUnit: TemperatureUnit
    @State private var mainKind: PainKind
    // Apart from `state`: the name is asked for on the main kind's page, so it is a state of that
    // page alone.
    @State private var naming = MainKindNaming.closed
    // The name typed for another kind, which starts as the one picked before, if any.
    @State private var otherName: String
    // Each page's step is held here rather than in the page, whose own state ViewInspector can't
    // read, and the list's rows say where each stands.
    @State private var calendarStep: CalendarStep
    @State private var healthStep = HealthStep.checking
    @State private var medicationStep = MedicationStep.checking
    @State private var syncStep: SyncStep
    @State private var analyticsGranted: Bool
    @State private var matchStep: MatchNotificationStep
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin), since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    @ScaledSpacing(.betweenGroups) private var titleSpacing
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    // Read here and handed to the pages that write it, rather than read again in a child view,
    // which ViewInspector builds outside SwiftUI and can leave at the simulator's value.
    @Environment(\.deviceName) private var deviceName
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

    // Its own stack, as no screen around it gives one, for the pages it pushes.
    private var settings: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: titleSpacing) {
                    Text("Settings")
                        .font(.screenTitle)
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    rows
                }
                // The rows span the width between the margins in a regular width too, so each value
                // and chevron ends at the trailing margin; the pages hold their sentences to the
                // readable width.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.margin)
            }
            .background(Color.surface)
            // The title above stands for the bar's, which shows on a page to take the person back.
            .navigationTitle("Settings")
            .toolbar(.hidden, for: .navigationBar)
            // Presented by a flag over the page rather than by the item, which ViewInspector can't
            // follow into.
            .navigationDestination(isPresented: showsPage) {
                if let page {
                    pageView(page)
                }
            }
        }
        // The back button a page shows is the stack's own, which takes the front blue here rather
        // than the system's tint.
        .tint(Color.front)
        // Each starts from its step, so a button is drawn as pressed before the question shows. On
        // the stack rather than its page, so the list's rows say where each stands and going back to
        // the list doesn't stop a question; leaving the settings, for the onboarding or the sources
        // too, does, and coming back starts it again.
        .task(id: calendarStep) {
            guard let next = await calendarStep.outcome(calendarService: calendarService) else { return }
            calendarStep = next
        }
        .task(id: healthStep) {
            guard let next = await healthStep.outcome(healthService: healthService) else { return }
            healthStep = next
        }
        .task(id: medicationStep) {
            guard let next = await medicationStep.outcome(healthService: healthService) else { return }
            medicationStep = next
        }
        .task(id: matchStep) {
            guard let next = await matchStep.outcome(preference: matchNotification) else { return }
            matchStep = next
        }
        .task(id: syncStep) {
            guard let next = await syncStep.outcome(deviceSync: deviceSync) else { return }
            syncStep = next
        }
        // A pass the app runs meanwhile, as it comes to the front, says where syncing stands too.
        .task {
            for await status in deviceSync.statusUpdates() where syncStep.takesUpdates {
                syncStep = .settled(status)
            }
        }
    }

    // A row a page, each with where its setting stands, so the list answers most questions without
    // opening one.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(SettingsPage.allCases.enumerated()), id: \.element) { index, page in
                if index > 0 {
                    Hairline()
                }
                SettingsRow(page, value: value(of: page), spokenValue: spokenValue(of: page)) {
                    self.page = page
                }
            }
        }
    }

    @ViewBuilder private func pageView(_ page: SettingsPage) -> some View {
        switch page {
        case .units:
            UnitsPage(
                unit: $unit,
                temperatureUnit: $temperatureUnit,
                unitPreference: unitPreference,
                temperaturePreference: temperaturePreference
            )
        case .mainKind:
            MainKindPage(mainKind: $mainKind, naming: $naming, otherName: $otherName, kindPreference: kindPreference)
        case .dataAndPermissions:
            SettingsPageLayout(title: page.title) {
                VStack(alignment: .leading, spacing: sectionSpacing) {
                    CalendarSection(step: $calendarStep, calendarService: calendarService, deviceName: deviceName)
                    // Beside the calendar, as both are what the app may learn from beyond the weather.
                    HealthSection(step: $healthStep, healthService: healthService, deviceName: deviceName)
                    // Under Health, as the doses come from it, through a sheet of their own.
                    MedicationSection(step: $medicationStep, healthService: healthService)
                }
            }
        case .notifications:
            SettingsPageLayout(title: page.title) {
                MatchNotificationSection(step: $matchStep, preference: matchNotification, mainKind: mainKind, deviceName: deviceName)
            }
        case .sync:
            SettingsPageLayout(title: page.title) {
                SyncSection(step: $syncStep, deviceSync: deviceSync, deviceName: deviceName)
            }
        case .analytics:
            SettingsPageLayout(title: page.title) {
                AnalyticsSection(granted: $analyticsGranted, analytics: analytics, deviceName: deviceName)
            }
        case .about:
            AboutPage(showOnboarding: { state = .onboarding }, showSources: { state = .sources })
        }
    }

    /// Whether a page shows over the list; going back lets go of it.
    private var showsPage: Binding<Bool> {
        Binding(
            get: { page != nil },
            set: { shows in
                if !shows { page = nil }
            }
        )
    }

    /// What `page`'s row shows of its setting now, or nil for a page that holds none.
    private func value(of page: SettingsPage) -> String? {
        switch page {
        case .units: "\(unit.symbol) · \(temperatureUnit.symbol)"
        case .mainKind: mainKind.title
        case .dataAndPermissions: dataValue
        case .notifications: matchStep.isOn ? "On" : "Off"
        case .sync: syncStep.value
        case .analytics: analyticsGranted ? "On" : "Off"
        case .about: nil
        }
    }

    /// What VoiceOver says of `page`'s setting: the units by name, as it would spell a symbol out.
    private func spokenValue(of page: SettingsPage) -> String? {
        page == .units ? "\(unit.name), \(temperatureUnit.name)" : value(of: page)
    }

    // What the person let the app read, by name, as the page's sections do; "Off" while none is,
    // and while each is still being checked.
    /// The data the predictions read beyond the weather: "Health on", "Calendar and Health on".
    private var dataValue: String {
        let names = [
            calendarStep.isInUse ? "Calendar" : nil,
            healthStep.isInUse ? "Health" : nil,
            medicationStep.isInUse ? "Medications" : nil
        ].compactMap { $0 }
        return switch names.count {
        case 0: "Off"
        case 1: "\(names[0]) on"
        case 2: "\(names[0]) and \(names[1]) on"
        default: "\(names.dropLast().joined(separator: ", ")) and \(names[names.count - 1]) on"
        }
    }
}

extension SettingsView {
    /// What the screen shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        /// The list, and the page pushed over it, if any.
        case settings
        /// The onboarding, shown again.
        case onboarding
        /// The studies the onboarding cites.
        case sources
    }
}
