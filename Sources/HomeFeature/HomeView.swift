import Afluent
import BarometerService
import Clocks
import DependencyInjection
import DesignSystem
import HealthService
import HistoryBackfill
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import PressureHistory
import PressureTrend
import PressureUnits
import SwiftUI
import TriggerFeature
import WeatherHistory

/// The home screen: the air pressure now, in very large type and the person's unit, with the time
/// it was read, and under it whether the pressure is rising, steady or falling.
///
/// The large figure is the weather source's newest sea-level pressure for where the person is, and
/// under it, in smaller type, the phone barometer's newest reading of the pressure right where the
/// phone is. Until the history holds a weather reading, the barometer's reading is the large figure,
/// labelled as the phone barometer's. Weather readings the weather fill stores while the screen
/// shows replace the figure and the trend as they arrive.
///
/// The trend is the change over the last three hours, with an arrow and in words, and over the last
/// twenty-four, from the weather source's sea-level readings in the history alone, never from the
/// barometer, which moves with the person's altitude. Until the history holds weather readings from
/// about three hours before the newest reading, the screen says so instead.
///
/// Under the trend, in large type, is the forecast's day ahead from the newest weather reading, read
/// at its place, over its hours after now by the log's clock: "Falling 0.20 inHg by 6:00 PM tomorrow"
/// or "Steady for the next day". Nothing shows without a place, or when it fails or takes over ten seconds.
///
/// The unit is the one the person picked in Settings, read again each time the screen appears.
///
/// Under the trend is the risk of the person's main kind of pain in the next 24 hours, in large type,
/// and under it a smaller line for each other kind they have logged (see `MigraineRiskModel`), all of
/// it worked out again each time an entry is logged or removed here. The risks and the forecast stay
/// in `HomeModel` between appearances, so the screen shows them again at once.
///
/// While the screen shows, it reads the barometer and keeps the first reading of each minute in the
/// pressure history, with roughly where it was taken when the person has let the app use their
/// location.
/// On a device with no barometer, such as an iPad, the weather source's pressure shows alone, and
/// nothing is recorded; until the history holds a weather reading, the screen says it is waiting for
/// the weather. When the person has turned motion access off, the weather's pressure shows with a
/// line under it saying why the barometer's doesn't; with no weather reading either, the screen says
/// motion access is off and offers a button that opens the app's page in Settings.
///
/// In a regular width, a full-screen iPad's, the risk stands beside the pressure rather than under
/// it, and the words, the panels and the buttons keep to the width a line reads well at.
///
/// At the bottom of the screen, whatever the barometer is doing and however large the text, a large
/// button logs the person's main kind of pain (Settings), starting now, by the migraine log's clock:
/// "I have a migraine" until they pick another, then "I have joint pain", "I have a headache", and
/// so on. Above the pressure, the screen then says in large text when it was logged, or that it
/// wasn't saved, naming its kind. The button is off while an entry is being saved, so a double tap
/// logs one; each tap after the confirmation logs another. An entry tapped for is kept even when the
/// person leaves the screen before it is saved.
///
/// Under it, a smaller full-width "Log another kind of pain" button opens a panel at the top of what
/// scrolls with a large button for each kind: Migraine, Headache, Joint pain, Back pain and Other.
/// At the accessibility text sizes that button is at the end of what scrolls instead, so the large
/// button and the words above it keep the room.
/// Joint pain then asks where, which the person may skip, and Other asks for a short name; the kind
/// picked is logged as the large button logs, with the same words and Undo.
///
/// Under the words, while Undo shows and after, the screen asks what came before the entry
/// (`LoggedEntryTriggers`); nothing there is required, and the large button still logs with one tap.
///
/// For ten seconds after a migraine is logged, by the home screen's clock, a large Undo button
/// shows under the words. Tapping it removes that migraine from the log, and the words then say it
/// was removed, or that it wasn't. Once the time is up the button goes and the words stay. Like the
/// save, a removal tapped for runs to the end when the person leaves the screen meanwhile.
///
/// A migraine goes to Apple Health once Undo can't take it back, the first time after HealthKit's
/// sheet asks the person, and each time the screen loads, the migraines logged before it go there
/// too; so does a headache, and no other kind. The words are about the log alone.
///
/// When the history or the log holds records under a key this device doesn't hold and key sharing
/// doesn't bring it, the top of the screen offers to start a new history (StartOverPanel), asking
/// once more before it removes them from this device, to the end even if the person leaves.
public struct HomeView: View {
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @ConstructorInjected(Container.storedWeatherReadings) private var storedReadings: StoredWeatherReadings
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    // The screen's clock: how long Undo shows, and how long the forecast is waited for.
    @ConstructorInjected(Container.homeClock) private var homeClock: AnyClock<Duration>
    @ConstructorInjected(Container.weatherForecastService) private var forecastService: WeatherForecastService
    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.dataKeySharing) private var keySharing: DataKeySharing
    @State private var state = ViewState.waiting
    // Apart from `state`: the log button works whatever the barometer is doing, so the screen shows
    // one of each, and one enum of both would need a case for every pair.
    @State private var logState = MigraineLogState.ready
    // Held rather than made: it outlives the screen, which the tab bar makes again each time.
    @ConstructorInjected(Container.homeModel) private var model: HomeModel
    // Apart from `state` and `logState`: it shows over whatever the barometer and the log are doing.
    @State private var startOver = StartOverModel()
    // An input to how a reading renders rather than a state of its own. The preference isn't
    // observable, so the screen reads it when it is made and again each time it appears.
    @State private var unit: PressureUnit
    // The kind the large button logs, read like the unit, as the preference isn't observable either.
    @State private var mainKind: PainKind
    // The panel for logging another kind, open while there is one; apart from `logState`, since it
    // opens and closes over any state of the log, and an enum of both would need every pair.
    @State private var picking: PainKindPicker.Choice?
    // What came before the entry just logged, apart from `logState`: a change of it must not restart
    // the wait Undo is keyed by. Shown while `logState` offers it for the same entry.
    @State private var triggers: TriggerSelection?
    // The name being typed for Other among the triggers, while its field shows.
    @State private var triggerNaming: TriggerPicker.Naming?
    // The gaps between lines grow with the text; the side margin stays fixed, since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .title) private var sectionSpacing: CGFloat = 32
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    // The words' environment is read here and handed to the views that write it, rather than read
    // again in a child view: see ShownPressureView.
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.deviceName) private var deviceName
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its barometer, pressure history, location service, stored weather readings,
    /// unit preference, migraine log and clock, Health service and queue, the record of migraines not
    /// kept yet, home clock, migraine risk service, main kind preference, key sharing, weather
    /// forecast and the model it keeps its risks and forecast in.
    public init() {
        // Through the macros' stored resolvers, since `unitPreference` is a computed property of
        // self, which can't be read until every stored property, `_unit` included, has a value.
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
        _mainKind = State(initialValue: _kindPreference.wrappedValue.kind)
    }

    public var body: some View {
        // Centered when it fits, and scrolling rather than truncating when the largest text sizes
        // make it taller than the space above the button.
        GeometryReader { geometry in
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: sectionSpacing) {
                        Group {
                            StartOverPanel(model: startOver, deviceName: deviceName)
                            painKindPicker
                            migraineLogAnswer
                            LoggedEntryTriggers(offered: logState.taggable, selection: $triggers, naming: $triggerNaming, log: migraineLog)
                        }
                        // On an iPad, the words and the panels over the figures keep to the width
                        // a line reads well at.
                        .readableContentWidth()
                        PressureAndRisk(spacing: sectionSpacing) {
                            content
                        } risk: {
                            model.risk.view(mainKind: mainKind, unit: unit, locale: locale)
                        }
                        if dynamicTypeSize.isAccessibilitySize {
                            otherKindButton
                                .readableContentWidth()
                        }
                    }
                    .padding(margin)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    // A mark at the top of what scrolls, apart from the content, to scroll to.
                    .overlay(alignment: .top) { Color.clear.frame(height: 0).id(Self.topID) }
                }
                .scrollBounceBehavior(.basedOnSize)
                // The words appear at the top of what scrolls; a person who had scrolled down to the
                // time of the reading is brought back up to them, margin and all, and to Undo below
                // them, and a screen already at its top stays put. Not when Undo's time runs out,
                // which changes nothing the person reads.
                .onChange(of: logState) {
                    guard logState.answersATap else { return }
                    withAnimation(reduceMotion ? nil : .smooth) {
                        scroller.scrollTo(Self.topID, anchor: .top)
                    }
                }
                // The panel opens at the top of what scrolls, out of sight of a person scrolled down.
                .onChange(of: picking == nil) {
                    guard picking != nil else { return }
                    withAnimation(reduceMotion ? nil : .smooth) {
                        scroller.scrollTo(Self.painKindPickerID, anchor: .top)
                    }
                }
            }
        }
        // Pinned below what scrolls rather than in it, so the button is on screen at every text size
        // without scrolling. The words stay in what scrolls, at its top: at the largest text sizes
        // they run to more lines than a pinned bar could hold and leave room for the pressure, and
        // at the end of what scrolls they would start below what shows. Undo goes with the words it
        // takes back, which leave room for it above the pinned button at every text size.
        // At the accessibility sizes the two pinned buttons took two fifths of the screen and hid
        // Undo at the scroll's edge, so there the rarer "Log another kind of pain" goes to the end
        // of what scrolls, and one-tap logging stays pinned.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: lineSpacing) {
                MainKindButton(mainKind: mainKind, isBusy: logState.isBusy) {
                    log(mainKind)
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    otherKindButton
                }
            }
            // As wide as the words over the figures on an iPad, rather than the whole screen.
            .readableContentWidth()
            .padding(.horizontal, margin)
            .padding(.vertical, lineSpacing)
            .background(.background)
        }
        .animation(reduceMotion ? nil : .smooth, value: state)
        .animation(reduceMotion ? nil : .smooth, value: logState)
        .task {
            unit = unitPreference.unit
            mainKind = kindPreference.kind
            HealthSync.catchUp(migraineLog: migraineLog, health: healthService, clock: clock, unkept: unkept, on: healthQueue)
            await showAndRecordReadings()
        }
        // Started by the tap through the state, as OnboardingView asks for each permission, so a
        // tap while it runs finds the button off. The writes themselves run apart from this task
        // (`append`, `remove`). A new state ends the last one's wait, so Undo's time stops when it is
        // tapped.
        .task(id: logState) {
            await advance(from: logState)
        }
        // Read again for each newer weather reading the fill stores (every 15 minutes at most),
        // rather than on a timer of its own; never kept in the history, which holds what was.
        .task(id: state.weather) {
            guard let latest = state.weather, !model.holdsForecast(for: latest) else { return }
            let read = await HomeForecast.reading(for: latest, from: forecastService, clock: homeClock)
            guard !Task.isCancelled else { return }
            model.keep(read, readFor: latest)
        }
        // Undo goes with the screen, so the migraine it was offered for is kept and copied to Health
        // now, and the screen comes back without it.
        .onDisappear {
            logState = logState.leave(health: healthService, unkept: unkept, queue: healthQueue)
            triggers = nil
            triggerNaming = nil
            startOver.screenLeft()
        }
        .followingMigraineRisk(model.risk, from: riskService, clock: homeClock)
        // A new history holds no entry, so the risks are worked out again.
        .followingStartOver(startOver, sharing: keySharing, history: historyStore, log: migraineLog) { model.risk.logChanged() }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .waiting:
            PressureMessage(title: "Reading the air pressure", detail: "It shows here in a moment.")
        case .reading(let shown, let tendency):
            VStack(spacing: sectionSpacing) {
                ShownPressureView(shown: shown, unit: unit, locale: locale, calendar: calendar, timeZone: timeZone, deviceName: deviceName)
                PressureTendencyView(label: PressureTendencyLabel(tendency, in: unit, locale: locale))
                if let latest = shown.weather, let ahead = model.forecast.dayAhead(from: latest, clock: clock) {
                    PressureOutlookView(
                        label: PressureOutlookLabel(ahead.outlook, now: ahead.now, in: unit, locale: locale, calendar: calendar, timeZone: timeZone)
                    )
                }
            }
        case .waitingForWeather:
            PressureMessage(title: "Waiting for the weather", detail: "The pressure from the weather service shows here shortly.")
        case .notAuthorized:
            MotionAccessMessage(spacing: sectionSpacing)
        }
    }

    /// The identifier of the top of what scrolls, which the words after a tap open.
    private static let topID = "top"

    @ViewBuilder private var migraineLogAnswer: some View {
        if let words = logState.homeWords(timeOfDay) {
            VStack(spacing: messageSpacing) {
                Text(words)
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("migraineLog")
                undoButton
            }
        }
    }

    /// The identifier the panel for another kind scrolls into sight by.
    private static let painKindPickerID = "painKindPicker"

    @ViewBuilder private var painKindPicker: some View {
        if let choice = picking {
            PainKindPicker(choice: Binding { choice } set: { picking = $0 }) { kind in
                picking = nil
                log(kind)
            } cancel: {
                picking = nil
            }
            .id(Self.painKindPickerID)
        }
    }

    private var otherKindButton: some View {
        OtherKindButton(isBusy: logState.isBusy) {
            picking = PainKindPicker.Choice()
        }
    }

    @ViewBuilder private var undoButton: some View {
        if let entry = logState.undoable {
            UndoButton(kind: entry.kind) {
                logState = .removing(entry)
            }
            .disabled(logState.isBusy)
        }
    }

    // LiveReadings reads the history and keeps each reading in it; the screen shows what it says.
    private func showAndRecordReadings() async {
        let readings = LiveReadings(
            readings: barometerService.readings(),
            historyStore: historyStore,
            locationService: locationService,
            storedReadings: storedReadings,
            clock: clock
        )
        await readings.run { update in
            show(ViewState(update))
        } sealedUnderMissingKey: {
            startOver.storeFailed()
        }
    }

    private func show(_ newState: ViewState) {
        guard !Task.isCancelled else { return }
        state = newState
    }

    // The work each state waits on is the history screen's too (MigraineLogState.outcome); what the
    // screen does with the end of it is its own.
    /// Does what `logState` waits on: the save or the removal a tap started, Undo's time, or the copy
    /// to Health once the migraine is kept; then shows what it ended in.
    private func advance(from logState: MigraineLogState) async {
        let outcome = await logState.outcome(log: migraineLog, health: healthService, unkept: unkept, queue: healthQueue, undoClock: homeClock)
        guard let result = outcome else { return }
        answer(result, to: logState)
    }

    /// Shows `result`, the end of a save, a removal or Undo's time started in `started`, unless the
    /// screen went away or moved on to another state meanwhile.
    private func answer(_ result: MigraineLogState, to started: MigraineLogState) {
        // A tap can change the state after the work ends and before SwiftUI cancels this task, so
        // the work ends only the state it was started for, never a newer one: that is what the
        // person asked for last. An end the screen doesn't show offers no Undo, so it is kept.
        guard !Task.isCancelled, logState.compareExchange(expected: started, desired: result) else {
            result.abandon(health: healthService, unkept: unkept, queue: healthQueue)
            return
        }
        if result.changesTheLog { model.risk.logChanged() }
        if case .failed = result { startOver.storeFailed() }
        // The toggles follow the entry offered: new for each one logged, gone with one taken back.
        if triggers?.entry.id != result.taggable?.id {
            triggers = result.taggable.map(TriggerSelection.saved)
            triggerNaming = nil
        }
        // VoiceOver says the words that appear after a tap, which a person who can't see them would
        // otherwise have to go looking for. Not when Undo's time runs out, which changes no words.
        if result.answersATap, let words = result.homeWords(timeOfDay) {
            AccessibilityNotification.Announcement(words).post()
        }
    }

    /// Logs pain of `kind` starting now, keeping the entry Undo was offered for as this one replaces it.
    private func log(_ kind: PainKind) {
        if case .logged(let previous) = logState {
            HealthSync.save(previous, to: healthService, unkept: unkept, on: healthQueue)
        }
        logState = .saving(MigraineEntry(start: clock.now, kind: kind))
    }

    /// The time of day a migraine was logged at, in the screen's locale, calendar and time zone.
    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }
}
