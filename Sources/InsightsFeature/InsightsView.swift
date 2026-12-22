import DependencyInjection
import DesignSystem
import Foundation
import InsightsModule
import MigraineLog
import SwiftUI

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
/// cycle read back over), all four at once, and works the insights out off the main actor. It keeps
/// them in ``InsightsModel``, so coming back to the screen shows them at once; they are read and
/// worked out again only once the log, the history, the hour, the units, the main kind or what the
/// person shares changed, the last ones showing meanwhile, with "Updating…" under the note once that
/// takes over two seconds. It never asks for access: Settings does. When the log or the history
/// can't be read, it says so in plain words; the calendar or Health that can't be read is left out.
public struct InsightsView: View {
    // Held rather than made: it outlives the screen, which the tab bar makes again each time.
    @ConstructorInjected(Container.insightsModel) private var model: InsightsModel
    // An input to which kinds show rather than a state of its own, kept while the screen lives.
    @State private var filter = PainKindFilter.all
    // The hunches' builder, deletion and switch, here rather than in their section so ViewInspector
    // reads them live, as it can't a child view's @State.
    @State private var hunchEditing = HunchEditing.closed
    @State private var hunchRemoval = HunchRemoval.idle
    @State private var hunchAlertStep: HunchAlertStep
    // The gaps grow with the text; the side margin stays fixed, as History's does.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @Environment(\.locale) private var locale
    @Environment(\.deviceName) private var deviceName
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

    /// The screen, resolving the insights model, which holds its last answer and the services that
    /// work it out, from the current container.
    public init() {
        _hunchAlertStep = State(initialValue: HunchAlertStep(isOn: _model.wrappedValue.tellsWhenHunchesHold))
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text(InsightsCopy.title)
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                sentence(InsightsCopy.note, color: .textSecondary)
                    .accessibilityIdentifier("insightsNote")
                if model.isUpdating {
                    sentence(InsightsCopy.updating, color: .textSecondary)
                        .accessibilityIdentifier("insightsUpdating")
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(margin)
            .navigationTitle(InsightsCopy.title)
        }
        .task { await model.appeared(locale: locale) }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            sentence(InsightsCopy.loading, color: .textSecondary)
        case .insights(let kinds, let hunches, let units):
            let categories = kinds.map(\.category)
            let resolved = filter.resolved(among: categories)
            let shown = kinds.filter { resolved.shows($0.category) }
            KindPicker(categories: categories, filter: $filter)
            ForEach(shown, id: \.category) { kind in
                KindSection(kind: kind, showsName: shown.count > 1, units: units)
            }
            HunchesSection(
                shown: hunches,
                kinds: resolved.hunchKinds(among: categories),
                units: units,
                deviceName: deviceName,
                model: model,
                locale: locale,
                editing: $hunchEditing,
                removal: $hunchRemoval,
                alertStep: $hunchAlertStep
            )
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
}

extension PainKindFilter {
    // With one kind logged, or none (the main kind's insights), a hunch is about that kind, so its
    // card counts "migraines" rather than "entries", and stays about it once another kind is logged.
    /// The kinds a new hunch is about while the filter shows these among `categories`: the kind
    /// picked, the one kind shown, or every kind.
    fileprivate func hunchKinds(among categories: [PainKind.Category]) -> PainKindFilter {
        guard case .all = self, categories.count == 1, let only = categories.first else { return self }
        return .only(only)
    }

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
        /// Each kind's insights, in the categories' order, the person's hunches, and the units their
        /// thresholds show in.
        case insights([KindInsights], HunchesShown, InsightUnits)
        /// The log or the history couldn't be read.
        case failed
    }
}
