import Foundation
import MigrainePrediction
import WatchTransfer
import WidgetKit

/// What the complications show at one moment: the newest report the iPhone sent, as it reads at
/// ``date``, or none before the first.
struct PressureWidgetEntry: TimelineEntry, Equatable {
    /// When the complications show this entry.
    let date: Date
    /// The newest report the watch kept, or `nil` before the first.
    let report: PressureReport?

    // The Smart Stack raises the widget while the risk is high or moderate. A low risk, or none, makes
    // no claim, so the stack orders it by its own signals.
    /// How much the widget matters to the person now: more as the migraine risk rises.
    var relevance: TimelineEntryRelevance? {
        switch report?.risk {
        case .high: TimelineEntryRelevance(score: 1)
        case .moderate: TimelineEntryRelevance(score: 0.5)
        case .low, nil: nil
        }
    }

    /// Whether the report is older than ``PressureWidgetLabel/staleAge`` at ``date``.
    var isStale: Bool {
        guard let report else { return false }
        return date.timeIntervalSince(report.timestamp) > PressureWidgetLabel.staleAge
    }
}
