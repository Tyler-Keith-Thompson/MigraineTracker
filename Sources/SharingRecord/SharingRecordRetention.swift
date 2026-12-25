import Foundation

// Pure, apart from the store, so the rule can be tested against a plain reference.
//
// Each kind sent on a schedule has a cap of its own, so it can't push out the usage events and log
// lines, which share the first: the exporter sends performance data up to twice a minute, 86,400
// items in 30 days, each up to a thousand spans, and the flags are asked for every 15 minutes,
// 2,880 in 30 days. The file is written whole after each change, so the performance data keeps only
// the newest 200, and the flag checks, a few hundred bytes each, the newest 3,000, a month of them.
/// What the record keeps: the items sent in the last ``maximumAge``, newest first, at most
/// ``maximumCount`` usage events and log lines together, ``maximumPerformanceDataCount`` sends of
/// performance data and ``maximumFlagCheckCount`` feature flag checks.
package enum SharingRecordRetention {
    /// How long an item is kept: 30 days.
    package static let maximumAge: TimeInterval = 30 * 24 * 60 * 60
    /// The most usage events and log lines kept, together; past it the oldest of them go.
    package static let maximumCount = 2_000
    /// The most sends of performance data kept; past it the oldest go.
    package static let maximumPerformanceDataCount = 200
    /// The most feature flag checks kept; past it the oldest go.
    package static let maximumFlagCheckCount = 3_000

    /// The items of `items` the record keeps at `now`, newest first.
    ///
    /// An item sent exactly 30 days before `now` is kept, one sent after `now` too (the clock may
    /// have moved back). Of items sent at one moment, the one recorded later comes first. Each cap
    /// counts only its own kinds, so no kind pushes out another's.
    ///
    /// - Parameters:
    ///   - items: Items in the order they were recorded.
    ///   - now: The time an item's age is measured from.
    /// - Returns: The items no older than 30 days, newest first, each kind held to its cap.
    /// - Complexity: O(*n* log *n*) in the number of items.
    package static func kept(_ items: [SharedItem], now: Date) -> [SharedItem] {
        let oldestKept = now.addingTimeInterval(-maximumAge)
        let recent = items.enumerated().filter { $0.element.sentAt >= oldestKept }
        let newestFirst = recent.sorted { first, second in
            if first.element.sentAt != second.element.sentAt {
                return first.element.sentAt > second.element.sentAt
            }
            return first.offset > second.offset
        }
        var counts: [RetentionPool: Int] = [:]
        return newestFirst.map(\.element).filter { item in
            let pool = RetentionPool(item.kind)
            let count = counts[pool, default: 0] + 1
            counts[pool] = count
            return count <= pool.maximumCount
        }
    }
}

/// The kinds that share one cap.
private enum RetentionPool: Hashable {
    /// The usage events and the log lines.
    case usageAndLogs
    /// The performance data.
    case performanceData
    /// The feature flag checks.
    case flagChecks

    init(_ kind: SharedItem.Kind) {
        switch kind {
        case .usageEvent, .logLine: self = .usageAndLogs
        case .performanceData: self = .performanceData
        case .flagCheck: self = .flagChecks
        }
    }

    /// The most items of the pool kept.
    var maximumCount: Int {
        switch self {
        case .usageAndLogs: SharingRecordRetention.maximumCount
        case .performanceData: SharingRecordRetention.maximumPerformanceDataCount
        case .flagChecks: SharingRecordRetention.maximumFlagCheckCount
        }
    }
}
