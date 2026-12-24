import CalendarService
import CloudSync
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import OnboardingFeature
import PressureUnits
import SwiftUI
import SwiftUITracking
import Trackers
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
/// medications". Once each is granted, it shows a switch of the app's own instead, on until the
/// person turns it off, which stops the app reading that data at once, as iOS gives an app no way to
/// give up access it was granted; under each switch, where to remove the access for good (the
/// Settings app for the calendar, the Health app for the rest), with a button that opens it, shown
/// while the switch is off and behind "Remove access" while it is on. Turning a switch back on reads
/// again without asking, unless iOS says the person was never asked, when the section offers to ask.
///
/// Notifications says what a high risk does, asking "Are you having a migraine?" until the day-ahead
/// predictions are right 9 times in 10, then warning ahead, with how many were right so far; holds
/// "Tell me when the forecast looks like my migraine days", a switch, off until the person turns it
/// on, which then asks to allow notifications; and "Don't ask between", the hour the quiet hours
/// start and the hour they end, each picked from a menu on the person's clock and tracked.
///
/// Sync holds "Sync with your other devices", a switch, on until the person turns it off, over
/// where syncing stands in words, which follow each pass that ends while the settings show.
///
/// "Help improve Headfront" holds "Share how you use Headfront", a switch for usage analytics, off
/// until the person turns it on. Each unit picked and each flip of the sync switch and of the data
/// switches is tracked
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
    @ConstructorInjected(Container.calendarUsePreference) private var calendarUsePreference: CalendarUsePreference
    @ConstructorInjected(Container.healthUsePreference) private var healthUsePreference: HealthUsePreference
    @ConstructorInjected(Container.medicationUsePreference) private var medicationUsePreference: MedicationUsePreference
    @ConstructorInjected(Container.settingsURLOpener) private var urlOpener: URLOpener
    @ConstructorInjected(Container.quietHoursPreference) private var quietHoursPreference: QuietHoursPreference
    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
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
    @State var sharingRecord = SharingRecordModel() // Internal, so tests read where the record stands.
    @State private var matchStep: MatchNotificationStep
    @State private var precisionStep = DayAheadPrecisionStep.checking
    @State private var quietHours: QuietHours
    // The app's own switches, kept here as the units are and written through to their preferences,
    // which tell of a change made elsewhere through updates().
    @State private var inUse: Set<DataUseSwitched.Source>
    // The sources whose words on removing the access show while their switch is on.
    @State private var removalShown: Set<DataUseSwitched.Source> = []
    // Whether the Health app opens from here, which the system says once the data page shows.
    @State private var opensHealth = false
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin), since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    @ScaledSpacing(.betweenGroups) private var titleSpacing
    // Read here and handed to the pages that write it, rather than read again in a child view,
    // which ViewInspector builds outside SwiftUI and can leave at the simulator's value.
    @Environment(\.deviceName) private var deviceName
    @Environment(\.locale) private var locale
    // Read here, where the flips of the data switches are, as the screen is the view hosted.
    @Environment(\.tracker) private var tracker
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving the pressure and temperature unit preferences, the main kind
    /// preference, the calendar service, the Health service, the device sync, the usage analytics,
    /// the forecast notification's preference, the switches for the calendar, the Health data and
    /// the medications, what opens the Settings and Health apps, the quiet hours preference and the
    /// risk service from the current container.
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
        _quietHours = State(initialValue: _quietHoursPreference.wrappedValue.quietHours)
        _inUse = State(initialValue: DataUsePreferences(
            calendar: _calendarUsePreference.wrappedValue,
            health: _healthUsePreference.wrappedValue,
            medications: _medicationUsePreference.wrappedValue
        ).inUse)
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
                // It can turn analytics on, ask for access, turn sync off and pick a kind: each is read again.
                OnboardingView(showing: .everyPage) {
                    (analyticsGranted, mainKind, otherName) = (analytics.isGranted, kindPreference.kind, kindPreference.kind.otherName ?? "")
                    (calendarStep, syncStep) = (CalendarStep(calendarService.access), SyncStep(deviceSync.status))
                    (healthStep, medicationStep) = (.checking, .checking)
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
            if calendarStep == .asking { useAsked(.calendar) }
            guard let next = await calendarStep.outcome(calendarService: calendarService) else { return }
            calendarStep = next
        }
        .task(id: healthStep) {
            if healthStep == .asking { useAsked(.health) }
            guard let next = await healthStep.outcome(healthService: healthService) else { return }
            healthStep = next
        }
        .task(id: medicationStep) {
            if medicationStep == .asking { useAsked(.medications) }
            guard let next = await medicationStep.outcome(healthService: healthService) else { return }
            medicationStep = next
        }
        // A switch flipped elsewhere shows here too.
        .task { for await isOn in calendarUsePreference.updates() { inUse.set(.calendar, included: isOn) } }
        .task { for await isOn in healthUsePreference.updates() { inUse.set(.health, included: isOn) } }
        .task { for await isOn in medicationUsePreference.updates() { inUse.set(.medications, included: isOn) } }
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
        let values = rowValues
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(SettingsPage.allCases.enumerated()), id: \.element) { index, page in
                if index > 0 {
                    Hairline()
                }
                SettingsRow(page, value: values.value(of: page), spokenValue: values.spokenValue(of: page)) {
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
            DataAndPermissionsPage(
                calendarStep: $calendarStep,
                healthStep: $healthStep,
                medicationStep: $medicationStep,
                calendarService: calendarService,
                healthService: healthService,
                deviceName: deviceName,
                calendarUse: use(of: .calendar),
                healthUse: use(of: .health),
                medicationUse: use(of: .medications)
            )
            // Asked once the page shows, where the answer is read, so nothing changes on the list.
            .task {
                opensHealth = await urlOpener.canOpen(DataUseSwitched.Source.healthApp)
            }
        case .notifications:
            NotificationsPage(
                matchStep: $matchStep, matchPreference: matchNotification, precision: precisionStep, quietHours: quietHours,
                mainKind: mainKind, deviceName: deviceName, locale: locale, pickQuietHours: pickQuietHours
            )
            // Read each time the page shows, as a risk worked out since may have scored more.
            .task {
                guard let next = await DayAheadPrecisionStep.read(from: riskService) else { return }
                precisionStep = next
            }
        case .sync:
            SettingsPageLayout(title: page.title) {
                SyncSection(step: $syncStep, deviceSync: deviceSync, deviceName: deviceName)
            }
        case .analytics:
            AnalyticsPage(title: page.title, granted: $analyticsGranted, analytics: analytics, record: sharingRecord,
                          deviceName: deviceName, locale: locale)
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

    // What the person let the app read, as the page's sections say it: granted in iOS and its switch
    // on, so none while each is still being checked.
    /// What each row shows of its page's setting now.
    private var rowValues: SettingsRowValues {
        SettingsRowValues(
            unit: unit, temperatureUnit: temperatureUnit, mainKind: mainKind,
            dataInUse: inUse.granted(calendar: calendarStep, health: healthStep, medications: medicationStep),
            notificationsOn: matchStep.isOn, sync: syncStep, analyticsGranted: analyticsGranted
        )
    }
}

extension SettingsView {
    /// Where `source`'s switch stands, and what its controls do.
    private func use(of source: DataUseSwitched.Source) -> DataUseSwitch {
        let isOn = inUse.contains(source)
        let urlOpener = urlOpener
        return DataUseSwitch(
            isOn: isOn,
            showsRemoval: Binding(get: { removalShown.contains(source) }, set: { removalShown.set(source, included: $0) }),
            opensRemoval: source == .calendar || opensHealth,
            flip: { switchUse(of: source, on: !isOn) },
            openRemoval: {
                guard let url = source.removalURL else { return }
                // Unstructured, as a button's action can't await; the open only hops to the main actor.
                Task { await urlOpener.open(url) }
            }
        )
    }

    // The access is read again only when the switch is turned back on: iOS may have forgotten the
    // person's answer meanwhile, and then the section offers to ask rather than the switch showing
    // on over data the app can't read. Never asked here, so turning it back on shows nothing.
    /// Turns the app's use of `source` on or off as the person flipped its switch, and, turned back
    /// on, finds out again whether the person was asked.
    private func switchUse(of source: DataUseSwitched.Source, on isOn: Bool) {
        setUse(of: source, on: isOn)
        guard isOn else { return }
        switch source {
        case .calendar:
            calendarStep = CalendarStep(calendarService.access)
        case .health:
            if healthStep == .inUse { healthStep = .confirming }
        case .medications:
            if case .shared(let count) = medicationStep { medicationStep = .confirming(count: count) }
        }
    }

    // Asking is the person choosing to use the data, so a switch they turned off before comes back
    // on rather than the answer showing a switch that is off.
    /// Turns the app's use of `source` on as the person asks for its access, if it was off.
    private func useAsked(_ source: DataUseSwitched.Source) {
        guard !inUse.contains(source) else { return }
        setUse(of: source, on: true)
    }

    /// Keeps the quiet hours the person picked, and tracks the pick, never the hours.
    private func pickQuietHours(_ picked: QuietHours) {
        guard picked != quietHours else { return }
        quietHoursPreference.pick(picked)
        quietHours = picked
        tracker.track(QuietHoursPicked())
    }

    /// Writes `source`'s switch to its preference and the screen, and tracks the change.
    private func setUse(of source: DataUseSwitched.Source, on isOn: Bool) {
        tracker.track(DataUseSwitched(source: source, enabled: isOn))
        removalShown.remove(source)
        DataUsePreferences(calendar: calendarUsePreference, health: healthUsePreference, medications: medicationUsePreference)
            .turn(source, on: isOn)
        inUse.set(source, included: isOn)
    }
}
