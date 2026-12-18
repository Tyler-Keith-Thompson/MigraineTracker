import Afluent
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
import PressureHistory
import PressureTrend
import PressureUnits
import SwiftUI
import UIKit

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
/// The unit is the one the person picked in Settings, read again each time the screen appears.
///
/// Under the trend is the risk of a migraine in the next 24 hours, in large type (see
/// `MigraineRiskModel`), worked out again each time a migraine is logged or removed here.
///
/// While the screen shows, it reads the barometer and keeps the first reading of each minute in the
/// pressure history, with roughly where it was taken when the person has let the app use their
/// location.
/// When the device has no barometer, or the person has turned motion access off, the weather
/// source's pressure still shows, with a line under it saying why the barometer's doesn't. With no
/// weather reading either, the screen says so instead, and when motion access is off it offers a
/// button that opens the app's page in Settings.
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
/// Joint pain then asks where, which the person may skip, and Other asks for a short name; the kind
/// picked is logged as the large button logs, with the same words and Undo.
///
/// For ten seconds after a migraine is logged, by the home screen's clock, a large Undo button
/// shows under the words. Tapping it removes that migraine from the log, and the words then say it
/// was removed, or that it wasn't. Once the time is up the button goes and the words stay. Like the
/// save, a removal tapped for runs to the end when the person leaves the screen meanwhile.
///
/// A migraine goes to Apple Health once Undo can't take it back, the first time after HealthKit's
/// sheet asks the person, and each time the screen loads, the migraines logged before it go there
/// too; so does a headache, and no other kind. The words are about the log alone.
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
    @ConstructorInjected(Container.homeClock) private var undoClock: AnyClock<Duration>
    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @State private var state = ViewState.waiting
    // Apart from `state`: the log button works whatever the barometer is doing, so the screen shows
    // one of each, and one enum of both would need a case for every pair.
    @State private var logState = MigraineLogState.ready
    @State private var riskModel = MigraineRiskModel()
    // An input to how a reading renders rather than a state of its own. The preference isn't
    // observable, so the screen reads it when it is made and again each time it appears.
    @State private var unit: PressureUnit
    // The kind the large button logs, read like the unit, as the preference isn't observable either.
    @State private var mainKind: PainKind
    // The panel for logging another kind, open while there is one; apart from `logState`, since it
    // opens and closes over any state of the log, and an enum of both would need every pair.
    @State private var picking: PainKindPicker.Choice?
    // The gaps between lines grow with the text; the side margin stays fixed, since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .title) private var sectionSpacing: CGFloat = 32
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its barometer, pressure history, location service, stored weather readings,
    /// unit preference, migraine log and clock, Health service and queue, the record of migraines not
    /// kept yet, home clock, migraine risk service and main kind preference.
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
                        painKindPicker
                        migraineLogAnswer
                        content
                        riskModel.view()
                    }
                    .padding(margin)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                // The words appear at the top of what scrolls; a person who had scrolled down to the
                // time of the reading is brought back up to them, and to Undo below them. Not when
                // Undo's time runs out, which changes nothing the person reads.
                .onChange(of: logState) {
                    guard logState.answersATap else { return }
                    withAnimation(reduceMotion ? nil : .smooth) {
                        scroller.scrollTo(Self.migraineLogWordsID, anchor: .top)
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LogButtons(mainKind: mainKind, isBusy: logState.isBusy, spacing: lineSpacing) {
                log(mainKind)
            } openPicker: {
                picking = PainKindPicker.Choice()
            }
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
        // Undo goes with the screen, so the migraine it was offered for is kept and copied to Health
        // now, and the screen comes back without it.
        .onDisappear {
            logState = logState.leave(health: healthService, unkept: unkept, queue: healthQueue)
        }
        .followingMigraineRisk(riskModel, from: riskService)
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .waiting:
            message(title: "Reading the air pressure", detail: "The barometer's first reading is on its way.")
        case .reading(let shown, let tendency):
            VStack(spacing: sectionSpacing) {
                pressure(shown)
                PressureTendencyView(label: PressureTendencyLabel(tendency, in: unit, locale: locale))
            }
        case .unavailable:
            message(title: "No barometer", detail: "This device can't measure the air pressure.")
        case .notAuthorized:
            VStack(spacing: sectionSpacing) {
                message(
                    title: "Motion access is off",
                    detail: "Turn on Motion & Fitness in Settings to read the barometer."
                )
                Button("Open Settings") {
                    openSettings()
                }
                .accessibilityLabel("Open Settings to turn on Motion & Fitness")
                .font(.titleBold)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    @ViewBuilder private func pressure(_ shown: ShownPressure) -> some View {
        switch shown {
        case .weather(let weather, barometer: nil):
            pressure(PressureReadingLabel(weather, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
        case .weather(let weather, barometer: let barometer?):
            VStack(spacing: messageSpacing) {
                pressure(PressureReadingLabel(weather, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
                LocalPressureView(label: LocalPressureLabel(barometer, in: unit, locale: locale))
            }
        case .weatherWithoutBarometer(let weather, let error):
            VStack(spacing: messageSpacing) {
                pressure(PressureReadingLabel(weather, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
                LocalPressureView(label: LocalPressureLabel(error))
            }
        case .barometer(let barometer):
            pressure(PressureReadingLabel(barometer, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
        }
    }

    private func pressure(_ label: PressureReadingLabel) -> some View {
        VStack(spacing: lineSpacing) {
            // At the largest text sizes the figure is wider than the screen: it takes the largest
            // of these that fits on one line, rather than wrap or truncate a digit.
            ViewThatFits(in: .horizontal) {
                figure(label.pressure)
                figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.large)
            }
            Text(label.unit)
                .font(.titleBold)
                .foregroundStyle(Color.textSecondary)
            if let source = label.source {
                Text(source)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Wraps rather than truncates at the largest text sizes, where the stack around it
            // would otherwise hold it to one line.
            Text(label.updated)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label.accessibilityLabel)
        .accessibilityIdentifier("pressure")
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .displayFont()
            .foregroundStyle(Color.textPrimary)
    }

    private func message(title: String, detail: String) -> some View {
        VStack(spacing: messageSpacing) {
            Text(title)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pressure")
    }

    /// The identifier the words after a tap scroll into sight by.
    private static let migraineLogWordsID = "migraineLog"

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
            .id(Self.migraineLogWordsID)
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
        let outcome = await logState.outcome(log: migraineLog, health: healthService, unkept: unkept, queue: healthQueue, undoClock: undoClock)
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
        if result.changesTheLog { riskModel.logChanged() }
        // VoiceOver says the words that appear after a tap, which a person who can't see them would
        // otherwise have to go looking for. Not when Undo's time runs out, which changes no words.
        if result.answersATap, let words = result.homeWords(timeOfDay) {
            AccessibilityNotification.Announcement(words).post()
        }
    }
}

extension HomeView {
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

    private func openSettings() {
        if let settings = URL(string: UIApplication.openSettingsURLString) {
            openURL(settings)
        }
    }
}
