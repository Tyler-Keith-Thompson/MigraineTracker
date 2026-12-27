import DependencyInjection
import Foundation
import Observation
import SharingRecord
import UsageAnalytics

// A class held in SettingsView's state, as Home's MigraineRiskModel is: ViewInspector reads an
// @Observable model live, where it can't a pushed page's own @State, and the deletion it starts
// outlives the page that asked. The main actor, as every view that reads it is there.
/// Where the record of what Headfront shared stands on the settings screen: what was read, the
/// filter, the item opened, the deletion asked for, the anonymous ID, and the change made last.
@MainActor
@Observable
final class SharingRecordModel {
    /// What the record holds, as last read.
    var load = SharingRecordLoad.checking
    /// Whether the record's page shows over the analytics page.
    var showsRecord = false {
        didSet {
            guard showsRecord != oldValue else { return }
            // As they leave alone: one that failed after they left is said when they come back.
            if !showsRecord { forgetFailedDeletion() }
            lastChange = nil
        }
    }
    /// Which items the list shows.
    var filter = SharingRecordFilter.everything {
        didSet {
            forgetFailedDeletion()
            lastChange = nil
        }
    }
    /// The item whose detail shows over the record's page, if any.
    var opened: SharedItem? { didSet { if opened != oldValue { lastChange = nil } } }
    /// Whether the raw JSON of the item opened shows.
    var showsRawJSON = false
    /// Where deleting the record stands.
    var deletion = SharingRecordDeletion.idle { didSet { lastChange = nil } }
    /// The anonymous ID events go under now, as last read; nil before one is drawn.
    var anonymousID: UUID?
    // The person's next action clears it, each through the property it moves: a filter, an item opened,
    // a deletion asked for, the page left. Not a write of the same value, which SwiftUI makes as a page
    // it popped goes.
    /// The change the person made last on the record's page, which it says is done until their next
    /// action there or until they leave.
    private(set) var lastChange: SharingRecordChange?

    /// The removal running, which yields whether it worked.
    @ObservationIgnored private var removal: Task<Bool, Never>?

    // Resolved when first read rather than as the screen is made, so a test of a settings page that
    // never reads the record registers nothing for it. The container the screen was made in, as
    // SwiftUI runs the page's work outside any.
    @ObservationIgnored private let container = Container.current

    /// What the record's store is.
    private var store: SharingRecordStore {
        withContainer(container) { Container.sharingRecordStore() }
    }

    /// Reads the record, and the anonymous ID from `analytics`.
    ///
    /// A read that fails shows the failure only over nothing read before; a cancelled one changes
    /// nothing.
    func read(analytics: AnalyticsClient) async {
        anonymousID = analytics.anonymousID
        do {
            let items = try await store.items().execute()
            guard !Task.isCancelled else { return }
            load = .read(items)
        } catch is CancellationError {
            return
        } catch {
            if case .read = load { return }
            load = .failed
        }
    }

    // In a task of its own, which the settings going away doesn't stop, started here rather than by
    // the screen's task, which one going away before its next update would never start.
    /// Starts deleting the whole record, once the person confirmed; ``finishDeletion()`` shows how it
    /// went.
    func delete() {
        guard deletion == .confirming || deletion == .failed else { return }
        deletion = .deleting
        let store = store
        removal = Task {
            do {
                try await store.removeAll().execute()
                return true
            } catch {
                return false
            }
        }
    }

    // Awaited by SettingsView rather than by the record's page, as its steps are: going back to the
    // list, or opening an item meanwhile, doesn't stop the wait; leaving the settings does.
    /// Waits for the deletion running, if any, and shows how it went.
    ///
    /// - Returns: The words the page shows of it, or nil when none runs or the wait was cancelled.
    func finishDeletion() async -> String? {
        guard deletion == .deleting, let removal else { return nil }
        let removed = await removal.value
        guard !Task.isCancelled else { return nil }
        self.removal = nil
        guard removed else {
            deletion = .failed
            return SharingRecordWords.deleteFailed
        }
        load = .read([])
        opened = nil
        deletion = .idle
        lastChange = .recordDeleted
        return SharingRecordWords.deleted
    }

    /// Starts a new anonymous ID, so what is tracked next isn't linked to what went before.
    func startNewAnonymousID(analytics: AnalyticsClient) {
        analytics.startNewAnonymousID()
        anonymousID = analytics.anonymousID
        // First, as moving the deletion clears the last change.
        forgetFailedDeletion()
        lastChange = .newAnonymousID
    }

    /// Turns sharing on or off as the person flipped the switch, and reads the anonymous ID again,
    /// as turning it off gives it up and turning it on draws a new one.
    func setGranted(_ granted: Bool, analytics: AnalyticsClient) {
        analytics.setGranted(granted)
        anonymousID = analytics.anonymousID
        forgetFailedDeletion()
        lastChange = nil
    }

    /// Stops saying a deletion failed, as the person did something else, so the page says one thing at a
    /// time; the page offers the deletion as it did at first.
    private func forgetFailedDeletion() {
        if deletion == .failed { deletion = .idle }
    }
}

/// A change the person made on the record's page, which it says is done.
enum SharingRecordChange: Equatable {
    /// They deleted the record.
    case recordDeleted
    /// They started a new anonymous ID.
    case newAnonymousID
}

/// What the record holds, as the screen last read it.
enum SharingRecordLoad: Equatable {
    /// Being read for the first time.
    case checking
    /// Read: every item kept, newest first.
    case read([SharedItem])
    /// It couldn't be read, as the Keychain is locked or the file can't be opened.
    case failed
}

/// Where deleting the record stands.
enum SharingRecordDeletion: Equatable {
    /// Nothing asked.
    case idle
    /// The person asked; the page asks them to confirm.
    case confirming
    /// Deleting.
    case deleting
    /// The deletion failed; the page says so and offers it again, until the person does something else
    /// or leaves.
    case failed
}

/// Which items the record's list shows.
enum SharingRecordFilter: CaseIterable, Hashable {
    /// Every item.
    case everything
    /// The usage events sent to PostHog.
    case usageEvents
    /// The log lines sent to Axiom.
    case logLines
    /// The performance data sent to Axiom.
    case performanceData
    /// The feature flag checks PostHog answered.
    case flagChecks

    /// The filters offered for `items`: everything, then one for each kind they hold, in this
    /// type's order; none while they hold fewer than two kinds, where a chip would narrow nothing.
    static func choices(among items: [SharedItem]) -> [SharingRecordFilter] {
        let kinds = Set(items.map(\.kind))
        guard kinds.count > 1 else { return [] }
        return allCases.filter { filter in filter == .everything || kinds.contains { filter.includes(kind: $0) } }
    }

    /// The chip's words.
    var title: String {
        switch self {
        case .everything: "Everything"
        case .usageEvents: "Usage events"
        case .logLines: "What went wrong"
        case .performanceData: "Performance data"
        case .flagChecks: "Feature flag checks"
        }
    }

    /// The identifier tests find the chip by.
    var identifier: String {
        switch self {
        case .everything: "sharedFilterEverything"
        case .usageEvents: "sharedFilterUsageEvents"
        case .logLines: "sharedFilterLogLines"
        case .performanceData: "sharedFilterPerformanceData"
        case .flagChecks: "sharedFilterFlagChecks"
        }
    }

    /// Whether the list shows `item`.
    func includes(_ item: SharedItem) -> Bool {
        includes(kind: item.kind)
    }

    /// Whether the list shows items of `kind`.
    private func includes(kind: SharedItem.Kind) -> Bool {
        switch self {
        case .everything: true
        case .usageEvents: kind == .usageEvent
        case .logLines: kind == .logLine
        case .performanceData: kind == .performanceData
        case .flagChecks: kind == .flagCheck
        }
    }
}
