import Foundation
import MigraineLog

/// What the history's line charts mark: the entries logged in their period that the filter shows,
/// whether the marks show, and the words that say what they mark.
///
/// While every entry marked is a migraine, the marks are the dashed red lines alone, as they are
/// for a person who logs only migraines; once one is of another kind, each mark carries its kind's
/// symbol and the key under the charts names each kind marked.
struct PainMarks: Equatable {
    /// The entries logged in the charts' period that the filter shows, or nil while the log isn't
    /// read, or couldn't be.
    let entries: [MigraineEntry]?
    /// Whether the person shows the marks.
    let isShown: Bool
    /// Which kinds the filter shows.
    let filter: PainKindFilter
    /// Whether the log holds any kind other than a migraine, in or out of the period.
    let logHoldsOtherKinds: Bool

    /// The entries the charts mark: all of them while the marks show, none while they're hidden or
    /// not known.
    var marked: [MigraineEntry] {
        isShown ? entries ?? [] : []
    }

    /// Whether the marks tell their kinds apart, by a symbol on each and a key under the charts:
    /// only while an entry marked isn't a migraine.
    var distinguishesKinds: Bool {
        marked.contains { $0.kind.category != PainKind.migraine.category }
    }

    /// What the marks are, in words under a chart's title: "Dashed lines: migraines", "Dashed
    /// lines: pain you logged, by the key below the charts", or nil while nothing is marked.
    var caption: String? {
        guard !marked.isEmpty else { return nil }
        return distinguishesKinds ? "Dashed lines: pain you logged, by the key below the charts" : "Dashed lines: migraines"
    }

    /// What VoiceOver says a line marks: "3 migraines marked.", "2 migraines and 1 headache
    /// marked.", "No migraines in this period.", that they're hidden, or that they can't be shown;
    /// the kinds listed as `locale` joins a list, as the readout does.
    func spoken(in locale: Locale) -> String {
        // Unknown before hidden: the button that hides them isn't there while they're unknown.
        guard let entries else {
            return "Migraines can't be shown right now."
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
