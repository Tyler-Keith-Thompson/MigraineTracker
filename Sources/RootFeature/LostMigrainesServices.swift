import Afluent
import Announcements
import DependencyInjection
import DesignSystem
import HealthService
import MigraineLog
import MigraineLogging
import SwiftUI

// One value rather than eight more properties of the app's first view, which only hands them on.
/// The entries lost and what trying them again takes, resolved in the container the app's first view
/// is made in.
struct LostMigrainesServices: Sendable {
    @ConstructorInjected(Container.lostMigraines) var lost: LostMigraines
    @ConstructorInjected(Container.migraineLogStore) private var log: MigraineLogStore
    @ConstructorInjected(Container.healthService) private var health: HealthService
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.pendingHealthRemovals) private var removals: PendingHealthRemovals
    @ConstructorInjected(Container.healthWriteQueue) private var queue: SerialTaskQueue
    @ConstructorInjected(Container.announcementService) var announcements: AnnouncementService
    @ConstructorInjected(Container.migraineLogClock) var clock: WallClock

    // The task is on the main actor, where the card is read, as the record's own is.
    /// Tries the change `lost` holds again and has VoiceOver say what that ended in, to the end whatever
    /// shows meanwhile; nothing when it was dropped meanwhile, its entry gone.
    ///
    /// - Parameters:
    ///   - lost: The change to make, with its entry.
    ///   - dates: How its start is written.
    func retry(_ lost: LostMigraine, dates: LostMigraineDates) {
        guard let work = self.lost.retry(
            lost.id, log: log, health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), queue: queue
        ) else { return }
        let announcements = announcements
        Task { @MainActor in
            guard let ended = await work.value else { return }
            announcements.announce(ended.announcement(dates))
        }
    }
}

/// The card of the entries lost, over the screen it is put on top of, or nothing while there are none or
/// ``LostMigrainesCover`` shows them; VoiceOver says each as it is lost, wherever it shows.
struct LostMigrainesPanel: View {
    /// The entries lost and what trying them again takes.
    let services: LostMigrainesServices
    /// How an entry's start is written.
    let dates: LostMigraineDates
    /// Whether the card shows in the screen's place instead.
    let isCoveringScreen: Bool

    var body: some View {
        let entries = services.lost.entries
        // A container of its own, so the change is seen as the first entry comes.
        VStack(spacing: 0) {
            if !entries.isEmpty, !isCoveringScreen {
                LostMigrainesCard(services: services, dates: dates)
                    .padding(.horizontal, Spacing.margin)
                    .padding(.vertical, .betweenItems)
            }
        }
        // What a try from here ended in, `retry` says.
        .onChange(of: entries) { before, after in
            for lost in after where lost.isNewlyLost(since: before) {
                services.announcements.announce(lost.announcement(dates))
            }
        }
    }
}

/// The card of the entries lost in the screen's place, on the surface, scrolling when it is taller: the
/// accessibility text sizes, where a card over the screen would leave neither room to be read.
struct LostMigrainesCover: View {
    /// The entries lost and what trying them again takes.
    let services: LostMigrainesServices
    /// How an entry's start is written.
    let dates: LostMigraineDates

    var body: some View {
        ScrollView {
            LostMigrainesCard(services: services, dates: dates)
                .padding(.horizontal, Spacing.margin)
                .padding(.vertical, .betweenItems)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Under the status bar too, where the screen would show through.
        .background(Color.surface)
    }
}

extension LostMigrainesCard {
    /// The card of what `services` holds, whose buttons try an entry again and drop it there.
    fileprivate init(services: LostMigrainesServices, dates: LostMigraineDates) {
        self.init(entries: services.lost.entries, dates: dates) { lost in
            services.retry(lost, dates: dates)
        } dismiss: { lost in
            services.lost.dismiss(lost.id)
        }
    }
}

extension LostMigraine {
    // Not by the identifier alone: one saved from the card can be lost again, as its removal, and an edit
    // with another value; nor by the entry, as one whose start or kind changed since was told of already.
    /// Whether its change failed since the record held `before`.
    fileprivate func isNewlyLost(since before: [LostMigraine]) -> Bool {
        standing == .failed && !before.contains { $0.id == id && $0.change == change && $0.standing == .failed }
    }
}
