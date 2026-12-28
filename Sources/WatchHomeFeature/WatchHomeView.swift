import Announcements
import BarometerService
import DependencyInjection
import MigraineLog
import MigrainePrediction
import PressureUnits
import SwiftUI
import WatchTransfer

// A module of its own rather than in the watch app, so the watch simulator's tests reach it, and
// apart from IOS_MODULES, which build for iOS alone. It stays thin: what each tap and each state
// leads to is MigraineSender's, what goes to the iPhone BarometerRecorder's (WatchTransfer), and the
// words WatchPressureLabel's, where the Mac tests reach them.

/// The watch's one screen: the weather's sea-level pressure the iPhone sent, in large type and the
/// person's unit, beside its trend's arrow and over the trend in words and its change, the risk of the
/// person's main kind of pain as a badge, the button that logs that kind, with Undo for ten seconds
/// after, and a smaller one that logs another kind; a turn of the Digital Crown below, where the figure
/// came from and when, when the iPhone sent it, the watch barometer's reading, and a button that opens
/// what each symbol means.
///
/// The figure is the newest report the iPhone sent: the weather source's sea-level pressure, the
/// time it was for, in the unit the person picked on the iPhone, and the risk the iPhone worked out.
/// Its trend over three hours is an arrow beside it and words under it, "Pressure falling fast", over
/// the change. Once the weather is more than three
/// hours old, the screen says how old the weather is instead of its time. Below, apart from it, is when
/// the iPhone sent the report, and the watch barometer's newest reading of the pressure right where the
/// person is. Until a report arrives, the barometer's reading is the figure, in inches of mercury, and
/// before that the figure is "--".
///
/// While the app is in front, the screen reads the watch's barometer, and the first reading of each
/// minute goes to the iPhone's pressure history.
///
/// The button logs the main kind the person picked in the iPhone's Settings, which comes with the
/// iPhone's report: "I have a migraine" until a report says otherwise, then "I have joint pain", and
/// so on. What it logs goes to the iPhone once Undo's time runs out, or as soon as another kind is
/// logged in its place.
///
/// Once a tap logged an entry, the button itself says so, where the person is looking: a check mark
/// and "Migraine logged at 3:44 PM", with Undo under it, and it logs nothing more until Undo's time
/// runs out. Then it offers to log again, over the same words, and asks first when that would
/// probably repeat an entry logged on this watch, here or by Siri, in the last two hours: "You logged a migraine at 3:44 PM. Log
/// another?" An entry that wasn't saved, or was removed or couldn't be, says so under the button. Either
/// way the answer comes into view without the Digital Crown, VoiceOver says it, and a tap that saved or
/// failed to save is felt.
///
/// "Log another kind of pain", under the button, opens a sheet of large buttons for each kind, which
/// asks where a joint pain is and the name of a kind the app doesn't list. The kind picked is logged
/// and answered as the main kind is; one that probably repeats an entry is asked about in the sheet
/// first. Closing the sheet without picking logs nothing.
public struct WatchHomeView: View {
    @ConstructorInjected(Container.migraineSender) private var sender: MigraineSender
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.pressureReportReceiver) private var reportReceiver: PressureReportReceiver
    @ConstructorInjected(Container.barometerRecorder) private var recorder: BarometerRecorder
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.announcementService) private var announcements: AnnouncementService
    // What was logged on this watch lately, here or by Siri, which another tap for the same kind may repeat.
    @ConstructorInjected(Container.recentEntries) private var recentEntries: RecentEntries
    @State private var state = ViewState.waiting
    // Apart from `state`: the log button works whatever the pressure shows, so the screen shows one
    // of each, and one enum of both would need a case for every pair.
    @State private var logState = WatchLogState.ready
    // The entry another tap probably repeats, while the screen asks whether to log another. Apart from
    // `logState`, whose Undo time runs on under the question.
    @State private var askingToRepeat: MigraineEntry?
    /// Whether the sheet that asks which other kind of pain to log covers the screen.
    @State private var showsPainKinds = false
    // Held here rather than in the sheet, as ViewInspector reads only the state of the view it
    // inspects; apart from whether the sheet shows, as it still draws its step while it closes.
    /// What that sheet asks, and the name entered in it.
    @State private var painKindChoice = WatchPainKindPicker.Choice()
    /// Whether the legend, what each symbol means, covers the screen.
    @State private var showsLegend = false
    // Whether VoiceOver is on the log button, where it returns once the question is answered.
    @AccessibilityFocusState private var isLogButtonFocused: Bool
    // Where the screen is scrolled to: moved to the answer of each tap, and by the Digital Crown.
    @State private var scrollPosition = ScrollPosition(idType: Part.self)
    /// The least a button may be tall.
    private static let minimumTarget: CGFloat = 44
    // The minimum target at the default text size, growing with the text: Undo's, the legend button's
    // and that of the button for another kind.
    @ScaledMetric(relativeTo: .title3) private var smallButtonHeight = Self.minimumTarget
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its migraine sender, barometer, report receiver, recorder, clock,
    /// announcement service and the record of what was logged lately.
    public init() {}

    // The glance first, on the first screen: the figure with the trend's arrow, words and change, the risk
    // as a badge, the button. Where it came from and when, and the watch's own reading, are a turn of
    // the Digital Crown below, as a person checks them less often than they look.
    public var body: some View {
        let label = WatchPressureLabel(state, locale: locale, calendar: calendar, timeZone: timeZone)
        ScrollView {
            VStack(spacing: WatchSpacing.betweenItems) {
                WatchPressureFigure(label: label, trendColor: trendColor)
                if let risk {
                    riskBadge(risk)
                }
                // One part to scroll to, so what was logged and Undo come into sight together. Always
                // round the button, which would otherwise be a new one, without VoiceOver's focus, as
                // Undo comes and goes.
                VStack(spacing: WatchSpacing.betweenItems) {
                    logButton
                    undoButton
                }
                .id(Part.logButton)
                logWords
                logAnotherKindButton
                WatchPressureSource(label: label)
                    .padding(.top, WatchSpacing.betweenItems)
                // Last, as a person reads it once and seldom again.
                WatchLegendButton(isShowing: $showsLegend, legend: WatchLegend(unit: unit, locale: locale), minHeight: smallButtonHeight)
            }
            .scrollTargetLayout()
            // The last button clear of the screen's round corners where the margin is given up.
            .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? WatchSpacing.betweenGroups : 0)
            .multilineTextAlignment(.center)
        }
        .scrollPosition($scrollPosition)
        // At the largest text sizes a 40 mm watch holds what was logged and Undo between the clock
        // and the bottom edge, and no less: with the margin left there, the words' first line would
        // fade under the clock.
        .ignoresSafeArea(.container, edges: dynamicTypeSize.isAccessibilitySize ? .bottom : [])
        // To the nearest place that shows the whole answer, so a screen that shows it already stays
        // put, and the buttons move from under the finger no further than they must. The answer itself
        // comes in without an animation: while the content's height animates, a scroll goes no further
        // than the old height, which cuts off words added at the end. What was logged and Undo come as
        // one; where a long name makes them taller than the screen, at the largest text sizes, Undo and
        // the end of the words are what shows: Undo lasts ten seconds, and the words stay after it.
        .onChange(of: logState) {
            guard logState.answersATap else { return }
            withAnimation(reduceMotion ? nil : .smooth) {
                scrollPosition.scrollTo(id: logState.undoable == nil ? Part.logWords : .logButton, anchor: nil)
            }
        }
        // What became of a tap is felt as well as seen; Undo's time running out isn't a tap's answer.
        .sensoryFeedback(trigger: logState) { _, new in new.feedback }
        // watchOS draws every app dark; this keeps previews and any future light context the same.
        .preferredColorScheme(.dark)
        // While the app is in front: leaving it ends the reading, and the recording with it, which
        // sends what it gathered.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await showReadings()
        }
        // Started by a tap through the state, as the iPhone's home screen does: a new state ends the
        // last one's work, so Undo's time stops when it is tapped. Saves and removals run to the end
        // whatever happens to this task. SwiftUI starts it again for the same state when a sheet that
        // covered the screen goes away, so a save can run twice; the log keeps an entry once.
        .task(id: logState) {
            let started = logState
            guard let next = await sender.next(after: started), !Task.isCancelled else { return }
            // A tap can change the state after the work ends and before SwiftUI cancels this task,
            // so the work ends only the state it was started for, never a newer one.
            guard logState.compareExchange(expected: started, desired: next) else { return }
            recentEntries.update(with: next, at: clock.now)
            if next.answersATap, let words = next.words(timeOfDay, mainKind: mainKind) {
                announcements.announce(words)
            }
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    /// The risk the iPhone's newest report carries, or `nil` before one or without one.
    private var risk: WatchRiskLabel? {
        guard case .report(let report, _, _) = state else { return nil }
        return WatchRiskLabel(report)
    }

    // The iPhone's RiskBadge at the watch's size: the level's symbol and words in its color on a faint
    // fill of it.
    private func riskBadge(_ risk: WatchRiskLabel) -> some View {
        HStack(spacing: WatchSpacing.withinItem * 2) {
            Image(systemName: risk.symbolName)
                .accessibilityHidden(true)
            Text(risk.title)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.watchWords)
        .foregroundStyle(risk.level.color)
        .padding(.horizontal, WatchSpacing.betweenItems)
        .padding(.vertical, WatchSpacing.withinItem * 2)
        .background(Capsule().fill(risk.level.color.opacity(0.18)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(risk.accessibilityLabel)
        .accessibilityIdentifier("migraineRisk")
    }

    /// The trend arrow's color: the front blue rising or steady, amber falling, the signal red
    /// falling fast.
    private var trendColor: Color {
        guard case .report(let report, _, _) = state else { return .watchFront }
        return report.trend.color
    }

    // Until the iPhone sends its first report, inches of mercury, as WatchPressureLabel writes the
    // barometer's reading.
    /// The unit the iPhone's newest report shows pressures in.
    private var unit: PressureUnit {
        guard case .report(let report, _, _) = state else { return .inchesOfMercury }
        return report.unit
    }

    /// The kind the log button logs: the main kind in the iPhone's newest report, a migraine before
    /// one arrives.
    private var mainKind: PainKind {
        guard case .report(let report, _, _) = state else { return .migraine }
        return report.mainKind
    }

    // One button whose words and look change, rather than a button or a label: VoiceOver's focus is on
    // it when the tap is answered, and would be lost with a button that went away.
    private var logButton: some View {
        let confirmation = logState.undoable == nil ? nil : logState.words(timeOfDay, mainKind: mainKind)
        return Button {
            logMainKind()
        } label: {
            HStack(spacing: WatchSpacing.betweenItems) {
                // Left out at the largest sizes, where its width costs the words a line or more.
                if confirmation != nil, !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
                Text(confirmation ?? mainKind.firstPerson)
            }
        }
        .buttonStyle(WatchLogButtonStyle(isConfirming: confirmation != nil))
        .disabled(logState.isBusy || confirmation != nil)
        .accessibilityLabel(confirmation ?? mainKind.firstPerson)
        .accessibilityHint(confirmation == nil ? "Logs it, starting now, and sends it to your iPhone." : "")
        .accessibilityIdentifier("logMigraine")
        .accessibilityFocused($isLogButtonFocused)
        .confirmationDialog(
            askingToRepeat?.repeatQuestion(timeOfDay) ?? "",
            isPresented: isAskingToRepeat,
            titleVisibility: .visible,
            presenting: askingToRepeat
        ) { entry in
            Button("Log another") {
                askingToRepeat = nil
                isLogButtonFocused = true
                logState = sender.log(after: logState, kind: entry.kind)
            }
            Button("Cancel", role: .cancel) {
                askingToRepeat = nil
                isLogButtonFocused = true
            }
        }
    }

    /// Logs the main kind, starting now, or asks first when it probably repeats an entry.
    private func logMainKind() {
        if let entry = recentEntries.newestRepeat(of: mainKind, at: clock.now) {
            askingToRepeat = entry
        } else {
            logState = sender.log(after: logState, kind: mainKind)
        }
    }

    private var isAskingToRepeat: Binding<Bool> {
        Binding {
            askingToRepeat != nil
        } set: { isPresented in
            if !isPresented {
                askingToRepeat = nil
            }
        }
    }

    // While Undo shows, the button above says what was logged, so the words aren't said twice.
    @ViewBuilder private var logWords: some View {
        if logState.undoable == nil, let words = logState.words(timeOfDay, mainKind: mainKind) {
            Text(words)
                .font(.watchWords)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("migraineLog")
                .id(Part.logWords)
        }
    }

    @ViewBuilder private var undoButton: some View {
        if let entry = logState.undoable {
            Button {
                logState = .removing(entry)
            } label: {
                // No taller than the target needs at the largest sizes, where its one word leaves the
                // room to what was logged above it.
                Text("Undo")
                    .font(.watchAction)
                    .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? Self.minimumTarget : smallButtonHeight)
            }
            .buttonStyle(.bordered)
            .disabled(logState.isBusy)
            .accessibilityLabel("Undo the \(entry.kind.name) just logged")
            .accessibilityIdentifier("undoMigraine")
        }
    }

    private var logAnotherKindButton: some View {
        Button {
            painKindChoice = WatchPainKindPicker.Choice()
            showsPainKinds = true
        } label: {
            Text("Log another kind of pain")
                .font(.watchWords)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: smallButtonHeight)
        }
        .buttonStyle(.bordered)
        .disabled(logState.isBusy)
        .accessibilityLabel("Log another kind of pain")
        .accessibilityHint("Asks which kind, then logs it, starting now.")
        .accessibilityIdentifier("logAnotherKind")
        // Outside `disabled`, which the sheet would take on.
        .sheet(isPresented: $showsPainKinds) {
            WatchPainKindPicker(
                choice: $painKindChoice,
                timeOfDay: timeOfDay,
                announcements: announcements,
                pick: pick,
                logAnother: logPicked,
                cancel: { showsPainKinds = false }
            )
        }
    }

    // The question is a step of the sheet rather than the log button's dialog: SwiftUI drops a dialog
    // presented while a sheet closes.
    /// Logs the kind picked in the sheet, or asks there first when it probably repeats an entry.
    private func pick(_ kind: PainKind) {
        // A second tap can land while the sheet closes, and mustn't ask or log again.
        guard showsPainKinds else { return }
        if let entry = recentEntries.newestRepeat(of: kind, at: clock.now) {
            painKindChoice.step = .repeated(entry)
        } else {
            logPicked(kind)
        }
    }

    /// Closes the sheet and logs pain of `kind`, starting now.
    private func logPicked(_ kind: PainKind) {
        // As in `pick`: "Log another" can be tapped twice too.
        guard showsPainKinds else { return }
        showsPainKinds = false
        logState = sender.log(after: logState, kind: kind)
    }

    // WatchReadings reads the barometer and the reports and hands the readings to the recorder; the
    // screen shows what it says.
    private func showReadings() async {
        let readings = WatchReadings(
            readings: barometerService.readings(),
            reports: reportReceiver.reports(),
            recorder: recorder,
            clock: clock
        )
        await readings.run { newState in
            guard !Task.isCancelled else { return }
            state = newState
        }
    }

    /// The time of day as the screen writes it, in the person's locale, calendar and time zone.
    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }
}

extension WatchHomeView {
    /// The parts of the screen a tap's answer scrolls to.
    enum Part: Hashable {
        /// The log button, which says when an entry was logged while Undo can take it back, with Undo
        /// under it.
        case logButton
        /// The words under the button.
        case logWords
    }
}
