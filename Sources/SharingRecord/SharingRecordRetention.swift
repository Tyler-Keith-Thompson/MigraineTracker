import Foundation

// Pure, apart from the store, so the rule can be tested against a plain reference.
/// What the record keeps: the newest ``maximumCount`` items sent in the last ``maximumAge``.
package enum SharingRecordRetention {
    /// How long an item is kept: 30 days.
    package static let maximumAge: TimeInterval = 30 * 24 * 60 * 60
    /// The most items kept; past it the oldest go.
    package static let maximumCount = 2_000

    /// The items of `items` the record keeps at `now`, newest first.
    ///
    /// An item sent exactly 30 days before `now` is kept, one sent after `now` too (the clock may
    /// have moved back). Of items sent at one moment, the one recorded later comes first.
    ///
    /// - Parameters:
    ///   - items: Items in the order they were recorded.
    ///   - now: The time an item's age is measured from.
    /// - Returns: At most ``maximumCount`` items, none sent more than 30 days before `now`.
    /// - Complexity: O(*n* log *n*) in the number of items.
    package static func kept(_ items: [SharedItem], now: Date) -> [SharedItem] {
        let oldestKept = now.addingTimeInterval(-maximumAge)
        let recent = items.enumerated().filter { $0.element.sentAt >= oldestKept }
        let newestFirst = recent.sorted { first, second in
            first.element.sentAt != second.element.sentAt
                ? first.element.sentAt > second.element.sentAt
                : first.offset > second.offset
        }
        return newestFirst.prefix(maximumCount).map(\.element)
    }
}
