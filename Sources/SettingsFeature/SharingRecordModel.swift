import DependencyInjection
import Foundation
import Observation
import SharingRecord
import UsageAnalytics

// A class held in SettingsView's state, as Home's MigraineRiskModel is: ViewInspector reads an
// @Observable model live, where it can't a pushed page's own @State, and the deletion it starts
// outlives the page that asked. The main actor, as every view that reads it is there.
/// Where the record of what Headfront shared stands on the settings screen: what was read, the
/// filter, the item opened, the deletion asked for, and the anonymous ID.
@MainActor
@Observable
final class SharingRecordModel {
    /// What the record holds, as last read.
    var load = SharingRecordLoad.checking
    /// Whether the record's page shows over the analytics page.
    var showsRecord = false
    /// Which items the list shows.
    var filter = SharingRecordFilter.everything
    /// The item whose detail shows over the record's page, if any.
    var opened: SharedItem?
    /// Whether the raw JSON of the item opened shows.
    var showsRawJSON = false
    /// Where deleting the record stands.
    var deletion = SharingRecordDeletion.idle
    /// The anonymous ID events go under now, as last read; nil before one is drawn.
    var anonymousID: UUID?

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

    // In a task of its own, which the page going away doesn't stop.
    /// Deletes the whole record, once the person confirmed.
    func delete() {
        guard deletion == .confirming || deletion == .failed else { return }
        deletion = .deleting
        let store = store
        Task {
            do {
                try await store.removeAll().execute()
                load = .read([])
                opened = nil
                deletion = .idle
            } catch {
                deletion = .failed
            }
        }
    }

    /// Starts a new anonymous ID, so what is tracked next isn't linked to what went before.
    func startNewAnonymousID(analytics: AnalyticsClient) {
        analytics.startNewAnonymousID()
        anonymousID = analytics.anonymousID
    }

    /// Turns sharing on or off as the person flipped the switch, and reads the anonymous ID again,
    /// as turning it off gives it up and turning it on draws a new one.
    func setGranted(_ granted: Bool, analytics: AnalyticsClient) {
        analytics.setGranted(granted)
        anonymousID = analytics.anonymousID
    }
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
    /// The deletion failed; the page offers it again.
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
