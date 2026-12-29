import Foundation
import MigraineLog

/// What the history's line charts mark: the entries logged in their period that the filter shows,
/// whether the marks show, and the words that say what they mark.
///
/// While every entry marked is a migraine, the marks are the dashed red lines alone, as they are
/// for a person who logs only migraines; once one is of another kind, each mark carries its kind's
/// symbol and the key under the charts names each kind marked.
package struct PainMarks: Equatable {
    /// The entries logged in the charts' period that the filter shows, or nil while the log isn't
    /// read, or couldn't be.
    package let entries: [MigraineEntry]?
    /// Whether the person shows the marks.
    package let isShown: Bool
    /// Which kinds the filter shows.
    package let filter: PainKindFilter
    /// Whether the log holds any kind other than a migraine, in or out of the period, or held one
    /// when it was last read while it can't be now.
    package let logHoldsOtherKinds: Bool

    /// The marks of `entries`, the log's that the filter shows.
    package init(entries: [MigraineEntry]?, isShown: Bool, filter: PainKindFilter, logHoldsOtherKinds: Bool) {
        self.entries = entries
        self.isShown = isShown
        self.filter = filter
        self.logHoldsOtherKinds = logHoldsOtherKinds
    }

    /// The entries the charts mark: all of them while the marks show, none while they're hidden or
    /// not known.
    package var marked: [MigraineEntry] {
        isShown ? entries ?? [] : []
    }

    /// The entries marked, the first of each identifier alone, as a chart draws them.
    package var uniqueMarked: [MigraineEntry] {
        var seen = Set<UUID>()
        return marked.filter { seen.insert($0.id).inserted }
    }

    /// Whether the marks tell their kinds apart, by a symbol on each and a key under the charts:
    /// only while an entry marked isn't a migraine.
    package var distinguishesKinds: Bool {
        marked.contains { $0.kind.category != PainKind.migraine.category }
    }

    /// What the marks are, in words under a chart's title: "Upright: migraines", "Upright:
    /// pain you logged, by the key below the charts", or nil while nothing is marked.
    package var caption: String? {
        guard !marked.isEmpty else { return nil }
        return distinguishesKinds ? "\(Self.look): pain you logged, by the key below the charts" : shortCaption
    }

    /// The same in as few words as fit one line of a caption with more to say: "Upright: migraines",
    /// "Upright: pain", or nil while nothing is marked.
    package var shortCaption: String? {
        guard !marked.isEmpty else { return nil }
        return "\(Self.look): \(distinguishesKinds ? "pain" : "migraines")"
    }

    // Not "dashed", though the marks are: the forecast's lines are too, and by that word.
    /// The one word every chart's caption tells the marks by.
    private static let look = "Upright"

    /// What VoiceOver says a line marks: "3 migraines marked.", "2 migraines and 1 headache
    /// marked.", "No migraines in this period.", that they're hidden, or that what the filter shows
    /// can't be shown ("Migraines can't be shown right now.", "Your pain log can't be shown right
    /// now."); the kinds listed as `locale` joins a list, as the callout does.
    package func spoken(in locale: Locale) -> String {
        // Unknown before hidden: the button that hides them isn't there while they're unknown.
        guard let entries else {
            return filter.unknown(logHoldsOtherKinds: logHoldsOtherKinds)
        }
        guard isShown else {
            return logHoldsOtherKinds ? "Marks hidden." : "Migraines hidden."
        }
        guard !entries.isEmpty else {
            return switch filter {
            case .only(let category): "No \(category.kind.plural) in this period."
            case .all: logHoldsOtherKinds ? "Nothing logged in this period." : "No migraines in this period."
            }
        }
        let categories = PainKind.Category.present(in: entries)
        let counted = categories.map { category in
            category.kind.counted(entries.count { $0.kind.category == category })
        }
        return "\(counted.formatted(.list(type: .and).locale(locale))) marked."
    }
}
