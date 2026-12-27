import Announcements
import CalendarService
import Clocks
import CloudSync
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import OnboardingFeature
import OptionalFeatures
import PressureUnits
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

/// The settings screen: a short list of rows under its title, each the name of a page, the setting's
/// value now in muted words trailing it ("inHg · °F", "Migraine", "Health on", "Off") and a chevron,
/// parted by hairlines, each pushing its page: Units, Your main kind of pain, Data and permissions,
/// Notifications, Sync, Help improve Headfront, Try new features, and About and sources.
///
/// Units holds the unit every pressure in the app shows in and the unit every temperature shows in,
/// each picked from two large choices and kept for later launches. Until the person picks a
/// temperature unit, the one of their region is marked.
///
/// "Your main kind of pain" is what the large button on Home, and the watch's, logs with one tap:
/// Migraine until the person picks another; Other asks for a short name.
///
/// Each pick is said to be in use under its choices (``SettingsPick``), and by VoiceOver, until the
/// next one or until the person goes back to the list.
///
/// Data and permissions holds "Use your calendar", which asks the person, with the system's
/// question, to let the app read how busy each day of their calendar is; "Use your Health data for
/// predictions", which asks with HealthKit's sheet; and "Use your medications for predictions",
/// which shows HealthKit's sheet of their medications to pick from, or, when HealthKit shows none, says
/// so and where to change which. Each then says where it stands
/// and, once granted, shows a switch of the app's own (``DataUseControls``), on until the person
/// turns it off, and where to remove the access for good. Turning a switch back on reads again
/// without asking, unless iOS says the person was never asked, when the section offers to ask.
///
/// Notifications says what a high risk does, a question or a warning ahead, with how many day-ahead
/// predictions were right so far; holds "Tell me when the forecast looks like my migraine days", a
/// switch, off until the person turns it on, which then asks to allow notifications; and "Don't ask
/// between", the hours the quiet hours start and end, each pick tracked.
///
/// Sync holds "Sync with your other devices", a switch, on until the person turns it off, over
/// where syncing stands in words, which follow each pass that ends while the settings show.
/// "Help improve Headfront" holds "Share how you use Headfront", a switch for usage analytics, off
/// until the person turns it on. Each unit picked and each flip of the sync switch and of the data
/// switches is tracked through the environment's tracker, which records it only while that switch is on.
///
/// "Try new features" holds a switch for each optional feature (``NewFeaturesPage``), off until the
/// person turns it on, whose flips are never tracked.
///
/// About and sources holds two buttons, one that shows the onboarding again and one that lists the
/// studies it cites, each in the screen's place, and the credit for the weather and air quality data.
///
/// What each page asks runs on the screen, so going back to the list mid-way doesn't stop it. Once the
/// person has answered, or a switch they flipped or a deletion they confirmed has ended, VoiceOver says
/// what the page shows of it, but for a data switch that stays on, which says so itself; what a page
/// reads as it opens, or a pass changes on its own, it doesn't.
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
    @ConstructorInjected(Container.settingsClock) private var clock: AnyClock<Duration>
    @ConstructorInjected(Container.quietHoursPreference) private var quietHoursPreference: QuietHoursPreference
    @ConstructorInjected(Container.optionalFeaturePreference) private var featurePreference: OptionalFeaturePreference
    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
    @ConstructorInjected(Container.announcementService) private var announcements: AnnouncementService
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
    @State private var featuresOn: Set<OptionalFeature>
    @State var sharingRecord = SharingRecordModel() // Internal, so tests read where the record stands.
    @State private var matchStep: MatchNotificationStep
    @State private var precisionStep = DayAheadPrecisionStep.checking
    @State private var quietHours: QuietHours
    // The pick the page showing says is in use, gone once the person leaves the page.
    @State private var lastPick: SettingsPick?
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

    /// The screen, resolving the preferences and switches it shows, the services its pages ask, what
    /// opens the Settings and Health apps and what VoiceOver says from the current container.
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
        _featuresOn = State(initialValue: _featurePreference.wrappedValue.turnedOn)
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
                    SettingsRows(values: rowValues) { page = $0 }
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
        // Each says what a tap ended in, never what the page read as it opened (SettingsStep).
        .following($calendarStep, announcements: announcements) { step in
            if step == .asking { useAsked(.calendar) }
            return await step.outcome(calendarService: calendarService)
        } words: { $0.words(deviceName: deviceName, isOn: inUse.contains(.calendar)) }
        .following($healthStep, announcements: announcements) { step in
            if step == .asking { useAsked(.health) }
            return await step.outcome(healthService: healthService)
        } words: { $0.words(isOn: inUse.contains(.health)) }
        .following($medicationStep, announcements: announcements) { step in
            if case .asking = step { useAsked(.medications) }
            return await step.outcome(healthService: healthService, clock: clock)
        } words: { $0.words(isOn: inUse.contains(.medications)) }
        // A switch flipped elsewhere shows here too.
        .task { for await isOn in calendarUsePreference.updates() { inUse.set(.calendar, included: isOn) } }
        .task { for await isOn in healthUsePreference.updates() { inUse.set(.health, included: isOn) } }
        .task { for await isOn in medicationUsePreference.updates() { inUse.set(.medications, included: isOn) } }
        .task { for await turnedOn in featurePreference.updates() { featuresOn = turnedOn } }
        .following($matchStep, announcements: announcements) { await $0.outcome(preference: matchNotification) }
            words: { $0.words(deviceName: deviceName) }
        .following($syncStep, announcements: announcements) { await $0.outcome(deviceSync: deviceSync) }
            words: { $0.words(deviceName: deviceName) }
        .task(id: sharingRecord.deletion) {
            if let words = await sharingRecord.finishDeletion() { announcements.announce(words) }
        }
        // A pass the app runs meanwhile, as it comes to the front, shows where syncing stands too.
        .task {
            for await status in deviceSync.statusUpdates() where syncStep.takesUpdates {
                syncStep = .settled(status)
            }
        }
    }

    @ViewBuilder private func pageView(_ page: SettingsPage) -> some View {
        switch page {
        case .units:
            UnitsPage(
                unit: $unit, temperatureUnit: $temperatureUnit, lastPick: $lastPick,
                unitPreference: unitPreference, temperaturePreference: temperaturePreference, announcements: announcements
            )
        case .mainKind:
            MainKindPage(
                mainKind: $mainKind, naming: $naming, otherName: $otherName, lastPick: $lastPick,
                kindPreference: kindPreference, announcements: announcements
            )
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
                matchStep: matchStepOnPage, matchPreference: matchNotification, precision: precisionStep,
                quietHours: quietHours, quietHoursJustPicked: lastPick == .quietHours,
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
                          deviceName: deviceName, locale: locale, announcements: announcements)
        case .newFeatures:
            NewFeaturesPage(turnedOn: $featuresOn, preference: featurePreference)
        case .about:
            AboutPage(showOnboarding: { state = .onboarding }, showSources: { state = .sources })
        }
    }

    /// Whether a page shows over the list; going back lets go of it and of what a tap there ended in.
    private var showsPage: Binding<Bool> {
        Binding(
            get: { page != nil },
            set: { shows in
                guard !shows else { return }
                (page, lastPick) = (nil, nil)
                medicationStep = medicationStep.withoutAnswer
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
            notificationsOn: matchStep.isOn, sync: syncStep, analyticsGranted: analyticsGranted, featuresOn: featuresOn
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
    /// on, finds out again whether the person was asked; VoiceOver says so when the switch doesn't stay.
    private func switchUse(of source: DataUseSwitched.Source, on isOn: Bool) {
        setUse(of: source, on: isOn)
        guard isOn else { return }
        switch source {
        case .calendar:
            let next = CalendarStep(calendarService.access)
            calendarStep = next
            if !next.isInUse, let words = next.words(deviceName: deviceName, isOn: true) { announcements.announce(words) }
        case .health:
            if healthStep == .inUse { healthStep = .confirming }
        case .medications:
            // A question already up reads the access again itself.
            if !medicationStep.isBusy, let count = medicationStep.sharedCount { medicationStep = .confirming(count: count) }
        }
    }

    // Asking is the person choosing to use the data, so a switch they turned off before comes back
    // on rather than the answer showing a switch that is off.
    /// Turns the app's use of `source` on as the person asks for its access, if it was off.
    private func useAsked(_ source: DataUseSwitched.Source) {
        guard !inUse.contains(source) else { return }
        setUse(of: source, on: true)
    }

    /// The forecast notification's step as its section moves it, which is the next action after a pick.
    private var matchStepOnPage: Binding<MatchNotificationStep> {
        Binding(get: { matchStep }, set: { (matchStep, lastPick) = ($0, nil) })
    }

    /// Keeps the quiet hours the person picked, says so, and tracks the pick, never the hours.
    private func pickQuietHours(_ picked: QuietHours) {
        guard picked != quietHours else { return }
        quietHoursPreference.pick(picked)
        (quietHours, lastPick) = (picked, .quietHours)
        announcements.announce(picked.inUseWords(locale: locale))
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
