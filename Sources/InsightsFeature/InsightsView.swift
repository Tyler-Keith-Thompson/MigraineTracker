import Afluent
import CalendarService
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import InsightsModule
import MigraineLog
import os
import PressureHistory
import PressureUnits
import SummaryWriting
import SwiftUI
import TrainingSetModule

/// The insights screen: what tended to come before the person's episodes of each kind of pain, in
/// plain words, with how sure each is.
///
/// Under the title, a note that stays: these are patterns, not causes; with few episodes some can be
/// chance; this isn't medical advice, and to share it with a doctor. Once the log holds two kinds or
/// more, large buttons pick "All kinds", the first pick, or one kind alone.
///
/// For each kind shown (named above its part when more than one shows): until five can be compared
/// with ordinary days (an episode with the history at its hour and a week before and after it, so
/// not one from the last week), how many are logged, why some wait or can't be compared (the weeks
/// after them, the weather at their hour or around it, other episodes too close), and the day
/// patterns can start, how many more to log, or, when episodes too close together hold them back,
/// what Headfront needs; from then, how many things were checked and how many stood out ("Checked
/// 19 things; 2 stood out."), and a card for each that did, strongest first, in one sentence of
/// large text with its counts against ordinary days, in the person's units, and how sure it is
/// (`Insights`). Then, under "Your latest migraines", an early look at the latest three episodes
/// the patterns don't cover yet (every one while fewer than five can be compared), none within a
/// day of another: a card for each rare event that came before them, with how often it comes before
/// ordinary days and "too early to tell", led by a summary of what they had in common (written on
/// the device by `SummaryWriter`, the template's words where it can't) and followed by a card for
/// each with the weather before and after it. Under them, what the person noted before the kind's
/// episodes, each with how many it came before. VoiceOver reads each card as one.
///
/// The screen reads the log, the pressure history of the year before now (with the four weeks
/// before it its controls reach into) and, once the person allows them, the calendar's load and the
/// Health data (from the 62 days before those weeks, which the person's usual values and their
/// cycle read back over), all four at once, each time it appears, and works the insights out off
/// the main actor, stopping when the screen goes away. It never asks for access: Settings does.
/// When the log or the history can't be read, it says so in plain words; the calendar or Health
/// that can't be read is left out.
public struct InsightsView: View {
    nonisolated private static let logger = Logger(subsystem: "InsightsFeature", category: "InsightsView")
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.mainPainKindPreference) private var mainKind: MainPainKindPreference
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.calendarService) private var calendarService: CalendarService
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.insightsCalendar) private var calendar: Calendar
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    @ConstructorInjected(Container.summaryWriter) private var summaryWriter: SummaryWriter
    @State private var state = ViewState.loading
    // An input to which kinds show rather than a state of its own, kept while the screen lives.
    @State private var filter = PainKindFilter.all
    // The gaps grow with the text; the side margin stays fixed, as History's does.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @Environment(\.locale) private var locale
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    // A year, as the risk model learns from, and the four weeks before it that the first episodes'
    // controls reach back into.
    /// How far back the insights read the history.
    static let analysisSpan: TimeInterval = (365 + 28) * 24 * 60 * 60
    // The risk service's span, for the same reason: the travel looks back 72 hours, and a reading
    // may be taken half an hour before an hour.
    /// How far before the first hour the history is read for its features.
    static let featureSpan: TimeInterval = 73 * 60 * 60

    /// The screen, resolving the migraine log and its clock, the main kind of pain, the pressure
    /// history, the calendar service and calendar, the Health service, the pressure and temperature
    /// unit preferences and the summary writer from the current container.
    public init() { }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text(InsightsCopy.title)
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                sentence(InsightsCopy.note, color: .textSecondary)
                    .accessibilityIdentifier("insightsNote")
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(margin)
            .navigationTitle(InsightsCopy.title)
        }
        .task { await load() }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            sentence(InsightsCopy.loading, color: .textSecondary)
        case .insights(let kinds, let units):
            let categories = kinds.map(\.category)
            let shown = kinds.filter { filter.resolved(among: categories).shows($0.category) }
            KindPicker(categories: categories, filter: $filter)
            ForEach(shown, id: \.category) { kind in
                KindSection(kind: kind, showsName: shown.count > 1, units: units)
            }
        case .failed:
            sentence(InsightsCopy.failed, color: .textPrimary)
        }
    }

    private func sentence(_ words: String, color: Color) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    // Up to now by the log's clock, which the migraines are dated by too. The four reads start
    // together, as none needs another's answer; leaving on an error cancels the others.
    /// Reads the log, the history, the calendar's load and the Health data, and works out each
    /// kind's insights.
    private func load() async {
        let now = clock.now
        let units = InsightUnits(
            pressureUnit: unitPreference.unit,
            temperatureUnit: temperaturePreference.unit,
            locale: locale,
            calendar: calendar
        )
        let hours = now.addingTimeInterval(-Self.analysisSpan) ..< now
        let read = DateInterval(start: hours.lowerBound.addingTimeInterval(-Self.featureSpan), end: now)
        // Copied out of the view, so the reads that start beside it hold the services, not the view.
        let migraineLog = migraineLog
        let historyStore = historyStore
        let newState: ViewState
        do {
            async let entries = migraineLog.entries(in: DateInterval(start: .distantPast, end: now)).execute()
            async let history = historyStore.entries(in: read).execute()
            async let load = calendarLoad(over: hours)
            async let health = healthSamples(over: hours)
            let kinds = try await KindInsights.analyzing(
                try await entries,
                history: try await history,
                hours: hours,
                calendar: calendar,
                shared: SharedData(calendarLoad: try await load, health: try await health)
            )
            // With nothing logged, the kind the one-tap button logs says how many to log.
            let shown = kinds.isEmpty ? [try .unlogged(mainKind.kind, calendar: calendar, now: now)] : kinds
            var summarized: [KindInsights] = []
            for var kind in shown {
                kind.summary = await summary(of: kind, units: units)
                summarized.append(kind)
            }
            newState = .insights(summarized, units)
        } catch is CancellationError {
            return
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            Self.logger.error("Reading the migraines failed: \(String(describing: error), privacy: .public)")
            newState = .failed
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the phone recorded.
            Self.logger.error("Reading the pressure history failed: \(String(describing: error), privacy: .public)")
            newState = .failed
        } catch {
            // The stores throw nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Reading for the insights failed: \(String(describing: error), privacy: .private)")
            newState = .failed
        }
        guard !Task.isCancelled else { return }
        state = newState
    }

    // The writer only when there is something to say: the sentence that nothing was unusual is one
    // the template says as well as any writer could.
    /// What `kind`'s latest episodes had in common, in the writer's words; how many things were
    /// checked when none has weather around it and no rare event came before them; `nil` without an
    /// early look, or when its rare events say it.
    private func summary(of kind: KindInsights, units: InsightUnits) async -> String? {
        guard let look = kind.insights.earlyLook, let around = kind.insights.weatherAround else { return nil }
        let painKind = kind.category.kind
        if let draft = InsightsCopy.summaryDraft(around, kind: painKind, units: units) {
            return await summaryWriter.write(draft)
        }
        return look.signs.isEmpty ? InsightsCopy.nothingUnusual(checked: around.summary.checked, episodes: look.starts.count, kind: painKind) : nil
    }

    // The calendar adds to the insights rather than making them: when it can't be read, the rest
    // still shows, its two events left unchecked.
    /// The calendar's load of the days of `hours` and the day after, or `nil` when the person hasn't
    /// let the app read it or it can't be read.
    private func calendarLoad(over hours: Range<Date>) async throws(CancellationError) -> CalendarLoad? {
        let days = DateInterval(start: hours.lowerBound, end: hours.upperBound.addingTimeInterval(24 * 60 * 60))
        do {
            return try await calendarService.load(in: days, calendar: calendar).execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.logger.notice("Reading the calendar failed, so the insights leave it out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

extension InsightsView {
    // As the calendar: Health adds events to check rather than making the insights, so a read that
    // fails leaves them out. HealthService reads nothing until the person was asked in Settings, so
    // this never prompts.
    /// The Health data of `hours` and the span before them the training set reads back over, or none
    /// when it can't be read.
    private func healthSamples(over hours: Range<Date>) async throws(CancellationError) -> HealthSamples {
        let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-TrainingSet.healthLookBack), end: hours.upperBound)
        do {
            return try await healthService.healthSamples(in: span).execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A HealthServiceError, payload-free, or nothing else.
            Self.logger.notice("Reading Health failed, so the insights leave it out: \(String(describing: error), privacy: .public)")
            return HealthSamples()
        }
    }
}

extension PainKindFilter {
    /// Whether the filter shows the kind `category`.
    fileprivate func shows(_ category: PainKind.Category) -> Bool {
        switch self {
        case .all: true
        case .only(let only): only == category
        }
    }
}

extension InsightsView {
    /// What the screen shows: a case for each state it can be in.
    enum ViewState: Equatable {
        /// The log and the history are being read and the insights worked out.
        case loading
        // One case for every kind, whether it has enough episodes or not: kinds differ, and each
        // says its own (``/InsightsModule/PatternSearch``).
        /// Each kind's insights, in the categories' order, and the units their thresholds show in.
        case insights([KindInsights], InsightUnits)
        /// The log or the history couldn't be read.
        case failed
    }
}
