import Afluent
import Announcements
import BarometerService
import Clocks
import DependencyInjection
import DesignSystem
import HealthService
import HistoryBackfill
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import PainKindFeature
import PressureHistory
import PressureTrend
import PressureUnits
import SwiftUI
import TriggerFeature
import WeatherHistory

/// The home screen: the air pressure now, in the person's unit, with the time it was read, the
/// curve of its last day and what it is doing, then the risk of the person's main kind of pain and the
/// button that logs it. At the default text size it fits an iPhone's screen without scrolling.
///
/// The figure is the weather source's newest sea-level pressure for where the person is, over faint
/// contours of its day, with the day's curve under it (the forecast's day after dashed), drawn on as
/// the screen appears unless Reduce Motion is on. Until the history holds a weather reading, the
/// barometer's is the figure, labelled as such. Weather readings stored while the screen shows replace
/// the figure and the trend as they arrive.
///
/// One line under the curve says what the pressure did and will do: an arrow colored by how much it
/// asks of the person (and shaped by its direction, so the color is never alone), the change over the
/// last three hours, then the forecast's day ahead from the newest weather reading, read at its place,
/// over its hours after now by the log's clock: "↓ -1.5 hPa in 3 h · falling 0.20 by 6:00 PM
/// tomorrow". The trend comes from the weather source's sea-level readings in the history alone,
/// never from the barometer, which moves with the person's altitude; until the history holds a
/// reading from about three hours before the newest, the line says so instead. The forecast shows
/// nothing without a place, or when it fails or takes over ten seconds. The unit is the one the
/// person picked in Settings, read again each time the screen appears.
///
/// Under the trend is the risk of the person's main kind of pain in the next 24 hours as a badge,
/// with one line on why (see `MigraineRiskModel`), worked out again each time an entry is logged or
/// removed here, and, until the person answers or puts it away, a row offering a notification when
/// it turns high. "Details" opens the rest: the barometer's reading, the change over 24 hours, which
/// of the person's days the forecast looks like and how sure the risk is, and the other kinds'
/// risks. The pressure with its trend and its day's line, the risks, the forecast and whether the
/// details are open stay in `HomeModel` between appearances, so the screen shows them again at once,
/// whole: the line draws itself on only the first time it shows. The history is read again only when
/// something other than the screen wrote to it meanwhile.
///
/// While the screen shows, it reads the barometer and keeps the first reading of each minute in the
/// pressure history, with roughly where it was taken when the person lets the app use their location.
/// On a device with no barometer, such as an iPad, the weather source's pressure shows alone, and
/// nothing is recorded; until the history holds a weather reading, the screen says it is waiting for
/// the weather. When the person has turned motion access off, the weather's pressure shows with a
/// line in the details saying why the barometer's doesn't; with no weather reading either, the screen says
/// motion access is off and offers a button that opens the app's page in Settings.
///
/// In a regular width (a full-screen iPad, a large iPhone held sideways) the day's curve fills the
/// screen under the reading and its trend, with words at its start, now and the forecast's turn, over
/// the risk and the details, open, in a row of cards (`RegularHome`); the pinned buttons keep to the
/// readable width, centered.
///
/// At the bottom of the screen, whatever the barometer is doing and however large the text, a large
/// button logs the person's main kind of pain (Settings), starting now, by the migraine log's clock:
/// "I have a migraine" until they pick another, then "I have joint pain", "I have a headache", and
/// so on. Above the pressure, the screen then says when it was logged, or that it
/// wasn't saved, naming its kind, and VoiceOver says the same. The button is off while an entry is
/// being saved, and until Undo's time runs out it says "Logged at 3:44 PM" itself, where the finger
/// is, and logs nothing more.
///
/// Logging a kind the log already holds within two hours, from the large button or the panel below,
/// wherever that entry was logged, asks first: "You logged a migraine at 3:44 PM. Log another?" It
/// asks about the entry the words are about when that is one, or else the newest in the log (see
/// `RepeatCheck`). With none, or when the log can't be read within a second, the entry is saved at
/// once, starting when the button was tapped. An entry tapped for is kept even when the person leaves
/// the screen before it is saved, without the question when the log was still being read.
///
/// Under it, a "Log another kind of pain" text button opens a panel at the top of what
/// scrolls with a large button for each kind: Migraine, Headache, Joint pain, Back pain and Other.
/// At the accessibility text sizes it keeps to one line, "Other pain" where the words don't fit, and
/// is at the end of what scrolls while Undo takes its place, and always on an iPhone held sideways.
/// Joint pain then asks where, which the person may skip, and Other asks for a short name; the kind
/// picked is logged as the large button logs, with the same words and Undo.
///
/// Under the words, while Undo shows and after, the screen asks what came before the entry
/// (`LoggedEntryTriggers`); nothing there is required.
///
/// For ten seconds after a migraine is logged, by the home screen's clock, a large Undo button
/// shows under the words, or pinned at the accessibility text sizes on a screen held upright. Tapping
/// it removes that migraine from the log, and the words then say it was removed, or that it wasn't.
/// Once the time is up the button goes and the words stay. A removal, like the save, runs to its end
/// when the person leaves the screen meanwhile.
///
/// A migraine goes to Apple Health once Undo can't take it back, the first time after HealthKit's
/// sheet asks the person, and each time the screen loads, the migraines logged before it go there
/// too; so does a headache, and no other kind. The words are about the log alone.
///
/// When the history, the log or the hunches hold records under a key this device lacks and key
/// sharing doesn't bring it, the top of the screen offers to start a new history (StartOverPanel),
/// asking once more before it removes them, to the end even if the person leaves, and VoiceOver says how it went.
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
    @ConstructorInjected(Container.pendingHealthRemovals) private var removals: PendingHealthRemovals
    private var records: HealthSyncRecords { HealthSyncRecords(unkept: unkept, removals: removals) }
    @ConstructorInjected(Container.lostMigraines) private var lost: LostMigraines
    // The screen's clock: how long Undo shows, and how long the log, read before a save, and the forecast
    // are waited for.
    @ConstructorInjected(Container.homeClock) private var homeClock: AnyClock<Duration>
    @ConstructorInjected(Container.weatherForecastService) private var forecastService: WeatherForecastService
    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.homeDefaults) private var homeDefaults: UserDefaults
    @ConstructorInjected(Container.announcementService) private var announcements: AnnouncementService
    private let startOverServices = StartOverServices()
    @State private var state: ViewState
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
    // Whether a tap repeats an entry, before it is saved; Undo's time in `logState` runs on under it.
    @State private var repeatCheck = RepeatCheck.idle
    // What came before the entry just logged, apart from `logState`: a change of it must not restart
    // the wait Undo is keyed by. Shown while `logState` offers it for the same entry.
    @State private var triggers: TriggerSelection?
    // The name being typed for Other among the triggers, while its field shows.
    @State private var triggerNaming: TriggerPicker.Naming?
    // The words' environment is read here and handed to the views that write it, rather than read
    // again in a child view: see PressureSection.
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.deviceName) private var deviceName
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its services, stores, preferences, clocks and records, and the model it keeps
    /// its pressure, risks and forecast in, starting from the pressure the model kept.
    public init() {
        // Through the macros' stored resolvers, since `unitPreference` is a computed property of
        // self, which can't be read until every stored property, `_unit` included, has a value.
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
        _mainKind = State(initialValue: _kindPreference.wrappedValue.kind)
        // The first frame shows what the last screen did, so nothing it holds arrives in a
        // transaction that animates, and the line isn't drawn on again.
        _state = State(initialValue: _model.wrappedValue.pressure)
    }

    public var body: some View {
        // One column from the top, scrolling when the largest text sizes make it taller than the space above the button.
        GeometryReader { geometry in
            ScrollViewReader { scroller in
                ScrollView {
                    HomeContent(
                        state: state,
                        model: model,
                        mainKind: mainKind,
                        unit: unit,
                        words: HomeContent.Words(locale: locale, calendar: calendar, timeZone: timeZone, deviceName: deviceName),
                        clock: clock,
                        dismissal: NotificationOfferDismissal(defaults: homeDefaults),
                        isRegular: horizontalSizeClass == .regular,
                        showsOtherKindButton: companion.leavesOtherKindToScroll,
                        room: HomeRoom(height: geometry.size.height - 2 * Spacing.margin.points, textSize: dynamicTypeSize)
                    ) {
                        panels
                    } otherKindButton: {
                        otherKindButton
                    }
                    .padding(Spacing.margin)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .topLeading)
                    // A mark at the top of what scrolls, apart from the content, to scroll to.
                    .overlay(alignment: .top) { Color.clear.frame(height: 0).id(Self.topID) }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollingToAnswers(of: logState, isPicking: picking != nil, with: scroller, reduceMotion: reduceMotion)
            }
        }
        // Pinned, so the button is on screen at every text size. The words scroll, as at the largest sizes a
        // pinned bar couldn't hold them, and Undo with them, but at the accessibility sizes (PinnedCompanion).
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PinnedActions(companion: companion, isBusy: isBusy, mainButton: mainButton, otherKindButton: otherKindButton, undo: undo)
                .padding(.horizontal, Spacing.margin)
                .padding(.vertical, .betweenItems)
                .background(Color.surface)
        }
        .background(Color.surface)
        // What became of a tap is felt as well as seen; Undo's time running out isn't a tap's answer.
        .sensoryFeedback(trigger: logState) { _, new in new.feedback }
        .animation(reduceMotion ? nil : .smooth, value: state)
        .animation(reduceMotion ? nil : .smooth, value: logState)
        .animation(reduceMotion ? nil : .smooth, value: repeatCheck)
        .task {
            unit = unitPreference.unit
            mainKind = kindPreference.kind
            HealthSync.catchUp(migraineLog: migraineLog, health: healthService, clock: clock, records: records, on: healthQueue)
            await showAndRecordReadings()
        }
        // Started by the tap through the state, as OnboardingView asks for each permission, so a
        // tap while it runs finds the button off. The writes themselves run apart from this task
        // (`append`, `remove`). A new state ends the last one's wait, so Undo's time stops when it is
        // tapped. A save is started by `save` itself.
        .task(id: logState) {
            if case .saving = logState { return }
            await advance(from: logState)
        }
        .followingRepeatCheck($repeatCheck, in: migraineLog, clock: homeClock, save: save)
        // Read again for each newer weather reading the fill stores (every 15 minutes at most),
        // rather than on a timer of its own; never kept in the history, which holds what was.
        .task(id: state.weather) {
            guard let latest = state.weather else { return }
            await model.readForecast(for: latest, from: forecastService, clock: homeClock)
        }
        // Undo goes with the screen, so the migraine it was offered for is kept and copied to Health
        // now, and the screen comes back without it. An entry still looked for in the log is saved
        // without asking, as nothing is left to ask on. A question already asked, or about to show, goes
        // unanswered and its entry isn't saved, as it probably repeats one the log holds.
        .onDisappear {
            if case .looking(let entry) = repeatCheck { save(entry) }
            repeatCheck = .idle
            logState = logState.leave(health: healthService, records: records, queue: healthQueue)
            triggers = nil
            triggerNaming = nil
            startOver.screenLeft()
        }
        .followingMigraineRisk(
            model.risk, from: riskService, dismissal: NotificationOfferDismissal(defaults: homeDefaults),
            clock: homeClock, announcements: announcements
        )
        .onChange(of: lost.changeCount) { model.risk.logChanged() }
        // A new history holds no entry, so the risks are worked out again.
        .followingStartOver(startOver, with: startOverServices, announcements: announcements, deviceName: deviceName) { model.risk.logChanged() }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var panels: some View {
        StartOverPanel(model: startOver, deviceName: deviceName)
        painKindPicker
        migraineLogAnswer
        LoggedEntryTriggers(offered: logState.taggable, selection: $triggers, naming: $triggerNaming, log: migraineLog, announcements: announcements)
    }

    private var mainButton: some View {
        MainKindButton(mainKind: mainKind, confirmation: logState.confirmation(of: mainKind, timeOfDay), isBusy: isBusy) {
            log(mainKind)
        }
        .modifier(RepeatQuestion(entry: $repeatCheck.asked, timeOfDay: timeOfDay) { save(MigraineEntry(start: clock.now, kind: $0)) })
    }

    @ViewBuilder private var migraineLogAnswer: some View {
        if let words = logState.homeWords(timeOfDay) {
            LogAnswerCard(words: words, logState: logState, companion: companion, isBusy: isBusy, undo: undo)
        }
    }

    private func undo(_ entry: MigraineEntry) {
        // A tap can come before Undo turns off, and the save to come would take the removal's place.
        guard !isBusy else { return }
        logState = .removing(entry)
    }

    @ViewBuilder private var painKindPicker: some View {
        if let choice = picking {
            PainKindPicker(choice: Binding { choice } set: { picking = $0 }, isBusy: isBusy) { kind in
                // A tap can come before the buttons turn off: the panel stays open, as nothing is logged.
                guard !isBusy else { return }
                picking = nil
                log(kind)
            } cancel: {
                picking = nil
            }
            .id(Self.painKindPickerID)
        }
    }

    /// What is pinned with the main button, which says where Undo and the button for another kind are.
    private var companion: PinnedCompanion {
        PinnedCompanion(textSize: dynamicTypeSize, height: verticalSizeClass, undoable: logState.undoable)
    }

    private var otherKindButton: some View {
        OtherKindButton(isOnOneLine: companion == .otherKindOnOneLine, isBusy: isBusy) { picking = PainKindPicker.Choice() }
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
        await readings.run(from: model.readings) { update in
            show(ViewState(update))
        } keep: { kept in
            model.keep(kept)
        } sealedUnderMissingKey: {
            startOver.storeFailed()
        }
    }

    private func show(_ newState: ViewState) {
        guard !Task.isCancelled else { return }
        state = newState
        model.keep(newState)
    }

    // The work each state waits on is the history screen's too (MigraineLogState.outcome); what the
    // screen does with the end of it is its own.
    /// Does what `logState` waits on (a save, a removal, Undo's time or the copy to Health), then shows what it ended in.
    private func advance(from logState: MigraineLogState) async {
        let outcome = await logState.outcome(log: migraineLog, health: healthService, records: records, queue: healthQueue, undoClock: homeClock)
        guard let result = outcome else { return }
        answer(result, to: logState)
    }

    /// Shows `result`, the end of a save, a removal or Undo's time started in `started`, unless the
    /// screen went away or moved on to another state meanwhile.
    private func answer(_ result: MigraineLogState, to started: MigraineLogState) {
        // A tap can change the state after the work ends and before SwiftUI cancels this task, so
        // the work ends only the state it was started for, never a newer one: that is what the
        // person asked for last. An end not shown is kept, with no Undo, or told over the next screen (RootView).
        guard !Task.isCancelled, logState.compareExchange(expected: started, desired: result) else {
            result.abandon(health: healthService, records: records, lost: lost, queue: healthQueue)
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
            announcements.announce(words)
        }
    }

    /// Whether an entry is being looked for in the log, saved or removed, which turns the buttons off.
    private var isBusy: Bool { logState.isBusy || repeatCheck.isLooking }

    // The one guard for both buttons: a person who can't tell that a tap was recorded taps again.
    /// Logs pain of `kind` starting now, or asks first when it probably repeats an entry: the one the
    /// words are about at once, or else one the log holds, looked for before the entry is saved.
    private func log(_ kind: PainKind) {
        guard !isBusy else { return }
        let entry = MigraineEntry(start: clock.now, kind: kind)
        if let logged = logState.loggedEntry, logged.isProbablyRepeated(by: kind, at: entry.start) {
            repeatCheck = .asking(about: logged)
        } else {
            repeatCheck = .looking(for: entry)
        }
    }

    // Started here rather than by the task keyed by `logState`, which SwiftUI starts on the screen's
    // next update: a screen going away before that update would lose the entry.
    /// Saves `entry`, keeping the one logged before it as this one replaces it.
    private func save(_ entry: MigraineEntry) {
        // One whose Undo time ran out too: its copy starts on the next update, which may show this one instead.
        // Once copied it is out of `unkept`, so this does nothing. Never `keep`, whose sheet would cover Undo.
        if let previous = logState.taggable {
            HealthSync.save(previous, to: healthService, records: records, on: healthQueue)
        }
        logState = .saving(entry)
        Task { await advance(from: .saving(entry)) }
    }

    /// The time of day a migraine was logged at, in the screen's locale, calendar and time zone.
    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }
}
