import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Observation

// The read lives here rather than in the view's `.task`, so collapsing the section or closing the
// drawer mid-read doesn't drop what it finds. Main actor, as the drawer and its views are: `state`
// changes there, and the read itself runs in the Health store. Nothing is logged: the events are
// health data, and the drawer is where the owner reads them.
/// What the Medication events entry has read: every dose event the Health store returns for the
/// last ``span``, before the Health service filters them.
///
/// The plugin holds one, so a read outlives any view that shows it.
@MainActor
@Observable
final class MedicationEventsModel {
    /// How far back a read reaches from the clock's time: 3 days.
    nonisolated static let span: TimeInterval = 3 * 24 * 60 * 60

    /// What the model last read, or that it is reading.
    private(set) var state = MedicationEventsState.notRead

    @ConstructorInjected(Container.healthServiceStore) @ObservationIgnored private var store: HealthStore
    @ConstructorInjected(Container.migraineLogClock) @ObservationIgnored private var clock: WallClock
    /// The read under way, if any.
    @ObservationIgnored private var job: Task<Void, Never>?

    /// Starts reading the dose events of the last ``span`` up to the clock's time, unless a read is
    /// already under way.
    ///
    /// ``state`` is ``MedicationEventsState/reading`` until it ends, then
    /// ``MedicationEventsState/read(_:in:)`` with every event the store returned, or
    /// ``MedicationEventsState/readFailed(_:)`` naming the store's error.
    ///
    /// - Returns: The read under way: this one, or the one already running, which this call leaves
    ///   alone.
    @discardableResult
    func refresh() -> Task<Void, Never> {
        if let job {
            return job
        }
        state = .reading
        let now = clock.now
        let interval = DateInterval(start: now.addingTimeInterval(-Self.span), end: now)
        let job = Task { [store] in
            do {
                let doses = try await store.medicationDoses(in: interval)
                state = .read(MedicationEvent.events(from: doses), in: interval)
            } catch {
                state = .readFailed(String(describing: error))
            }
            self.job = nil
        }
        self.job = job
        return job
    }
}

/// What the Medication events entry shows: nothing read yet, a read under way, its events, or its
/// failure.
enum MedicationEventsState: Hashable {
    case notRead
    case reading
    /// The events the store returned for `interval`, in the order ``MedicationEvent/events(from:)``
    /// gives.
    case read([MedicationEvent], in: DateInterval)
    /// The store's error, as Swift describes it.
    case readFailed(String)

    /// Whether a read is under way.
    var isReading: Bool {
        self == .reading
    }
}
