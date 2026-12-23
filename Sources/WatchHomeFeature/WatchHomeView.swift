import BarometerService
import DependencyInjection
import MigraineLog
import MigrainePrediction
import SwiftUI
import WatchTransfer

// A module of its own rather than in the watch app, so the watch simulator's tests reach it, and
// apart from IOS_MODULES, which build for iOS alone. It stays thin: what each tap and each state
// leads to is MigraineSender's, what goes to the iPhone BarometerRecorder's (WatchTransfer), and the
// words WatchPressureLabel's, where the Mac tests reach them.

/// The watch's one screen: the weather's sea-level pressure the iPhone sent, in large type and the
/// person's unit, beside its trend's arrow and over its change, the risk of the person's main kind of
/// pain as a badge, and the button that logs that kind, with Undo for ten seconds after; a turn of
/// the Digital Crown below, where the figure came from and when, and the watch barometer's reading.
///
/// The figure is the newest report the iPhone sent: the weather source's sea-level pressure, the
/// time it was for, and whether it is rising, steady or falling over three hours, in the unit the
/// person picked on the iPhone, and the risk the iPhone worked out. Once the report is more than three
/// hours old, the screen says how old instead of the time. Below is the watch barometer's newest
/// reading of the pressure right where the person is. Until a report arrives, the barometer's reading is the figure, in inches of
/// mercury, and before that the figure is "--".
///
/// While the app is in front, the screen reads the watch's barometer, and the first reading of each
/// minute goes to the iPhone's pressure history.
///
/// The button logs the main kind the person picked in the iPhone's Settings, which comes with the
/// iPhone's report: "I have a migraine" until a report says otherwise, then "I have joint pain", and
/// so on. What it logs goes to the iPhone once Undo's time runs out, never before.
public struct WatchHomeView: View {
    @ConstructorInjected(Container.migraineSender) private var sender: MigraineSender
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.pressureReportReceiver) private var reportReceiver: PressureReportReceiver
    @ConstructorInjected(Container.barometerRecorder) private var recorder: BarometerRecorder
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @State private var state = ViewState.waiting
    // Apart from `state`: the log button works whatever the pressure shows, so the screen shows one
    // of each, and one enum of both would need a case for every pair.
    @State private var logState = WatchLogState.ready
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title3) private var logButtonHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .title3) private var undoButtonHeight: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its migraine sender, barometer, report receiver, recorder and clock.
    public init() {}

    // The glance first, on the first screen: the figure with the trend's arrow and change, the risk
    // as a badge, the button. Where it came from and when, and the watch's own reading, are a turn of
    // the Digital Crown below, as a person checks them less often than they look.
    public var body: some View {
        let label = WatchPressureLabel(state, locale: locale, calendar: calendar, timeZone: timeZone)
        ScrollView {
            VStack(spacing: WatchSpacing.betweenItems) {
                pressure(label)
                if let risk {
                    riskBadge(risk)
                }
                logButton
                logAnswer
                source(label)
            }
            .multilineTextAlignment(.center)
        }
        // watchOS draws every app dark; this keeps previews and any future light context the same.
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .smooth, value: logState)
        // While the app is in front: leaving it ends the reading, and the recording with it, which
        // sends what it gathered.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await showReadings()
        }
        // Started by a tap through the state, as the iPhone's home screen does: a new state ends the
        // last one's work, so Undo's time stops when it is tapped. Saves and removals run to the end
        // whatever happens to this task.
        .task(id: logState) {
            let started = logState
            guard let next = await sender.next(after: started), !Task.isCancelled else { return }
            // A tap can change the state after the work ends and before SwiftUI cancels this task,
            // so the work ends only the state it was started for, never a newer one.
            logState.compareExchange(expected: started, desired: next)
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    // The arrow beside the figure in the trend's color, its shape saying the direction, so the color
    // is never alone; the change under it says the same in words.
    private func pressure(_ label: WatchPressureLabel) -> some View {
        VStack(spacing: WatchSpacing.withinItem) {
            HStack(alignment: .firstTextBaseline, spacing: WatchSpacing.withinItem) {
                if let symbolName = label.trend?.symbolName {
                    Image(systemName: symbolName)
                        .font(.watchAction)
                        .foregroundStyle(trendColor)
                        .accessibilityHidden(true)
                }
                Text(label.figure)
                    .font(.watchFigure)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let unit = label.unit {
                    Text(unit)
                        .font(.watchNote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label.accessibilityLabel)
            .accessibilityIdentifier("pressure")
            if let trend = label.trend {
                Text(trend.change ?? trend.title)
                    .font(.watchNote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(trend.accessibilityLabel)
                    .accessibilityIdentifier("pressureTendency")
            }
        }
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

    // Below the button, a turn of the Digital Crown away: where the figure came from and when (its
    // age once it is old), and the watch barometer's own reading.
    private func source(_ label: WatchPressureLabel) -> some View {
        VStack(spacing: WatchSpacing.withinItem) {
            Text(label.caption)
                .font(.watchNote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            if let note = label.note {
                Text(note.text)
                    .font(.watchNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(note.accessibilityLabel)
                    .accessibilityIdentifier("localPressure")
            }
        }
        .padding(.top, WatchSpacing.betweenItems)
    }

    /// The trend arrow's color: the front blue rising or steady, amber falling, the signal red
    /// falling fast.
    private var trendColor: Color {
        guard case .report(let report, _, _) = state else { return .watchFront }
        switch report.trend {
        case .rising, .steady, .unknown: return .watchFront
        case .falling: return .watchAmber
        case .fallingFast: return .watchSignal
        }
    }

    /// The kind the log button logs: the main kind in the iPhone's newest report, a migraine before
    /// one arrives.
    private var mainKind: PainKind {
        guard case .report(let report, _, _) = state else { return .migraine }
        return report.mainKind
    }

    private var logButton: some View {
        Button {
            logState = sender.log(after: logState, kind: mainKind)
        } label: {
            Text(mainKind.firstPerson)
                .font(.watchAction)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: logButtonHeight)
        }
        .buttonStyle(.borderedProminent)
        .tint(.watchAction)
        .disabled(logState.isBusy)
        .accessibilityLabel(mainKind.firstPerson)
        .accessibilityHint("Logs it, starting now, and sends it to your iPhone.")
        .accessibilityIdentifier("logMigraine")
    }

    @ViewBuilder private var logAnswer: some View {
        if let words = words(for: logState) {
            Text(words)
                .font(.watchWords)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("migraineLog")
        }
        if let entry = logState.undoable {
            Button {
                logState = .removing(entry)
            } label: {
                Text("Undo")
                    .font(.watchAction)
                    .frame(maxWidth: .infinity, minHeight: undoButtonHeight)
            }
            .buttonStyle(.bordered)
            .disabled(logState.isBusy)
            .accessibilityLabel("Undo the \(entry.kind.name) just logged")
            .accessibilityIdentifier("undoMigraine")
        }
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

    /// What the screen says under the button in `logState`, or nil when it says nothing.
    private func words(for logState: WatchLogState) -> String? {
        switch logState {
        case .ready, .saving:
            nil
        case .logged(let entry), .kept(let entry), .removing(let entry):
            "\(entry.kind.title) logged at \(entry.start.formatted(timeOfDay))"
        case .failed(let entry):
            "Your \(entry.kind.name) wasn't saved. Tap the button to try again."
        case .removed(let entry):
            "\(entry.kind.title) removed"
        case .notRemoved(let entry):
            "Your \(entry.kind.name) wasn't removed. You can delete it in History on your iPhone."
        }
    }
}

extension RiskLevel {
    /// The badge's color: the front blue low, amber moderate, the signal red high.
    fileprivate var color: Color {
        switch self {
        case .low: .watchFront
        case .moderate: .watchAmber
        case .high: .watchSignal
        }
    }
}
