import MigraineLog
import MigrainePrediction
import MigraineRiskService
import os

/// Where the Notifications page's read of each kind's day-ahead precision stands.
enum DayAheadPrecisionStep: Hashable {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "DayAheadPrecisionStep")

    /// Not read yet.
    case checking
    /// Read: each logged kind's precision, none for a kind with no entries.
    case read([PainKind.Category: DayAheadPrecision])
    /// The log couldn't be read, so how right the predictions have been is unknown.
    case unknown

    // SettingsView runs it as the page shows, so a risk worked out since the last visit counts.
    /// Reads each kind's precision from `riskService`; nil when the wait was cancelled.
    ///
    /// - Parameter riskService: The service that scores the predictions.
    /// - Returns: The step once read, or nil.
    static func read(from riskService: MigraineRiskService) async -> DayAheadPrecisionStep? {
        let step: DayAheadPrecisionStep
        do {
            step = .read(try await riskService.dayAheadPrecision().execute())
        } catch is CancellationError {
            logger.debug("Reading the day-ahead precision was cancelled")
            return nil
        } catch {
            // The page still says how the notifications work, without the counts.
            logger.notice("The day-ahead precision couldn't be read: \(String(describing: error), privacy: .public)")
            step = .unknown
        }
        return Task.isCancelled ? nil : step
    }

    /// What a high risk of `mainKind` does now, in a sentence or two: asks, with how right the
    /// predictions have been so far, or warns ahead.
    ///
    /// - Parameter mainKind: The kind of pain the person logs most, which the words name.
    func words(mainKind: PainKind) -> String {
        let kind = mainKind.category.kind
        let asks = "Headfront asks whether you have \(kind.withArticle) when your risk is high."
        guard case .read(let precisions) = self, let precision = precisions[mainKind.category], precision.predictions > 0 else {
            return "\(asks) Once its day-ahead predictions are right \(Self.ratio), it warns you ahead of time instead."
        }
        guard precision.stage == .asking else {
            return "Headfront now warns you when your \(kind.name) risk is high for the next 24 hours."
        }
        let counts = "\(asks) It won't warn you ahead of time until its day-ahead predictions are right \(Self.ratio): "
            + "\(precision.right) of \(precision.predictions) so far."
        // Right often enough but too few, or on too few days: the count alone would read as earned.
        return precision.isRightOftenEnough && !precision.isEnough
            ? "\(counts) It needs at least \(DayAheadPrecision.minimumPredictions) on \(DayAheadPrecision.minimumDays) different days first."
            : counts
    }

    // Only once the person logs another kind, as each kind's notification earns its warnings alone.
    /// A short line for each kind logged other than `mainKind`'s, in kind order: whether it asks or
    /// warns, and how right its predictions have been so far.
    ///
    /// - Parameter mainKind: The kind of pain the section's sentence is about.
    func otherKinds(besides mainKind: PainKind) -> [KindStanding] {
        guard case .read(let precisions) = self else { return [] }
        return precisions.keys.sorted().filter { $0 != mainKind.category }.compactMap { category in
            precisions[category].map { KindStanding(kind: category, words: $0.words(title: category.kind.title)) }
        }
    }

    /// "9 times in 10", the share right that earns warnings.
    private static var ratio: String {
        "\(DayAheadPrecision.requiredRight) times in \(DayAheadPrecision.requiredOutOf)"
    }
}

/// One kind's line on the Notifications page: whether its notification asks or warns.
struct KindStanding: Hashable {
    /// The kind.
    let kind: PainKind.Category
    /// Where it stands, in words: "Headache: asks; 3 of 5 day-ahead predictions right so far."
    let words: String
}

extension DayAheadPrecision {
    /// Whether at least 9 in 10 of the predictions counted were right, whether or not they are enough.
    fileprivate var isRightOftenEnough: Bool {
        right * Self.requiredOutOf >= predictions * Self.requiredRight
    }

    /// The line for a kind titled `title`.
    fileprivate func words(title: String) -> String {
        if stage == .warning { return "\(title): warns you ahead of time." }
        if predictions == 0 { return "\(title): asks; no day-ahead predictions yet." }
        return "\(title): asks; \(right) of \(predictions) day-ahead predictions right so far."
    }
}
