import Announcements
import DependencyInjection
import DesignSystem
import Foundation
import InsightsModule
import MigraineLog
import SwiftUI

/// The insights screen: what tended to come before the person's episodes of each kind of pain, in
/// plain words, with how sure each is.
///
/// Under the title, one short line that stays, "Patterns, not causes. Not medical advice.", beside a
/// button that shows the method notes under it: the note in full (with few episodes some can be
/// chance; share it with a doctor), how the patterns and the latest episodes are compared, and the
/// hours a card's changes span. Once the log holds two kinds or more, a row of chips picks "All
/// kinds", the first pick, or one kind alone. Each part stands under a heading of its own, so the
/// screen scans by heading; in a regular width its chips, cards and sections span the width between
/// the margins, and only its sentences keep to the readable width at the title's edge.
///
/// For each kind shown (named above its part when more than one shows), first, under "Your latest
/// migraines", an early look at the latest three episodes the patterns don't cover yet (every one
/// while fewer than five can be compared), none within a day of another: a summary of what they had
/// in common (written on the device by `SummaryWriter`, the template's words where it can't) and a
/// card for each, its day and two lines of figures, tapped open for the day after and how rare its
/// change was. Then, under "Patterns", until five can be compared with ordinary days, three short
/// lines at most: how many are logged, why some wait or can't be compared, and the day patterns can
/// start, how many more to log, or what Headfront needs; from then, how many things were checked and
/// how many stood out ("Checked 19 things; 2 stood out."), and a card for each that did, strongest
/// first, in one sentence with its counts against ordinary days, in the person's units, and how sure
/// it is (`Insights`). Last, closed until opened with how many each holds, "Also before them (N)",
/// a card for each rare event that came before the latest episodes, and "What you noted (N)"; then,
/// after every kind, "Your hunches (N)".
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
    @ConstructorInjected(Container.announcementService) private var announcements: AnnouncementService
    // An input to which kinds show rather than a state of its own, kept while the screen lives.
    @State private var filter = PainKindFilter.all
    // The hunches' builder, deletion and switch, here rather than in their section so ViewInspector
    // reads them live, as it can't a child view's @State.
    @State private var hunchEditing = HunchEditing.closed
    @State private var hunchRemoval = HunchRemoval.idle
    @State private var hunchAlertStep: HunchAlertStep
    // What the person opened: the method notes, a kind's closed sections, the hunches, an episode's card.
    @State private var opened: Set<InsightsDisclosure> = []
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin), as History's does.
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.withinItem) private var noteSpacing
    @Environment(\.locale) private var locale
    @Environment(\.deviceName) private var deviceName
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    /// work it out, and the announcement service from the current container.
    public init() {
        _hunchAlertStep = State(initialValue: HunchAlertStep(isOn: _model.wrappedValue.tellsWhenHunchesHold))
    }

    public var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: sectionSpacing) {
                    VStack(alignment: .leading, spacing: noteSpacing) {
                        Text(InsightsCopy.title)
                            .font(.screenTitle)
                            .foregroundStyle(Color.ink)
                            .accessibilityAddTraits(.isHeader)
                        MethodNotes(isOpen: $opened.isOpen(.methodNotes))
                        if model.isUpdating {
                            InlineNote(InsightsCopy.updating)
                                .accessibilityIdentifier("insightsUpdating")
                        }
                    }
                    // The title and the notes under it are words alone, held to the readable width.
                    .leadingReadableWidth()
                    // The chips, the cards and the sections span the width between the margins in a
                    // regular width too, the pattern cards two to a row across it; only sentences keep to
                    // the readable width, each where it stands.
                    VStack(alignment: .leading, spacing: sectionSpacing) {
                        content
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.margin)
                .navigationTitle(InsightsCopy.title)
            }
            // The builder stands under every card, so an earlier hunch changed there can be out of
            // sight as it closes. The least scroll that shows the card, and that it was saved.
            .onChange(of: hunchEditing.kept) { _, kept in
                guard let kept else { return }
                withAnimation(reduceMotion ? nil : .default) {
                    scroller.scrollTo(kept)
                }
            }
        }
        .background(Color.surface)
        .task { await model.appeared(locale: locale) }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            sentence(InsightsCopy.loading, color: .inkMuted)
        case .insights(let kinds, let hunches, let units):
            let categories = kinds.map(\.category)
            let resolved = filter.resolved(among: categories)
            let shown = kinds.filter { resolved.shows($0.category) }
            KindPicker(categories: categories, filter: $filter)
            ForEach(shown, id: \.category) { kind in
                KindSection(kind: kind, showsName: shown.count > 1, units: units, opened: $opened)
            }
            HunchesSection(
                shown: hunches,
                kinds: resolved.hunchKinds(among: categories),
                units: units,
                deviceName: deviceName,
                model: model,
                locale: locale,
                announcements: announcements,
                editing: $hunchEditing,
                removal: $hunchRemoval,
                alertStep: $hunchAlertStep,
                isOpen: $opened.isOpen(.hunches)
            )
        case .failed:
            sentence(InsightsCopy.failed, color: .ink)
        }
    }

    private func sentence(_ words: String, color: Color) -> some View {
        Text(words)
            .font(.bodyRegular)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .leadingReadableWidth()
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
