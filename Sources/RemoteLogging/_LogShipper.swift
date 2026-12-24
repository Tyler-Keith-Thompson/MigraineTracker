import Afluent
import Clocks
import DependencyInjection
public import FeatureFlags
import Foundation
import SharingRecord
import UsageAnalytics

// OSLogClient reads the log on its own schedule and hands each entry to the driver, which queues
// what may go. The person's consent has no stream of changes, so it is asked every 10 seconds: the
// driver starts on the polling once they share and comes off it once they don't, and the driver
// asks again for each entry, so nothing is queued in between. A batch goes once it holds 100 entries
// or a minute after the last, so a run of errors goes at once and a quiet app sends once a minute at
// most.
struct _LogShipper: LogShipper {
    /// How often the person's consent is asked.
    static let consentInterval: Duration = .seconds(10)
    /// The most entries a batch holds before it is sent.
    static let batchSize = 100
    /// How long a batch waits for more entries before it is sent.
    static let batchInterval: Duration = .seconds(60)

    @ConstructorInjected(Container.logPolling) private var polling: any LogPolling
    @ConstructorInjected(Container.analyticsClient) private var analytics: any AnalyticsClient
    @ConstructorInjected(Container.axiomIngestService) private var ingestService: any AxiomIngestService
    @ConstructorInjected(Container.remoteLoggingClock) private var clock: AnyClock<Duration>
    @ConstructorInjected(Container.sharingRecordStore) private var sharingRecord: SharingRecordStore
    @ConstructorInjected(Container.remoteLoggingFlagClient) private var flags: FlagClient

    func run(_ configuration: LogShippingConfiguration) async {
        guard let ingest = try? AxiomIngest(token: configuration.token, dataset: configuration.dataset) else {
            return
        }
        // Bounded as the outbox is, so a flood the batches can't keep up with keeps its newest.
        let (entries, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self, bufferingPolicy: .bufferingNewest(LogOutbox.capacity))
        let analytics = analytics
        let flags = flags
        let driver = RemoteLogDriver(
            subsystems: configuration.subsystems,
            context: configuration.context,
            isGranted: { analytics.isGranted },
            minimumLevel: { flags.value(of: .remoteLogLevel) },
            queue: queue
        )
        let sender = LogSender(analytics: analytics, ingestService: ingestService, ingest: ingest, sharingRecord: sharingRecord)
        let sharing = Sharing(analytics: analytics, driver: driver, polling: polling, sender: sender)
        let clock = clock
        await withDiscardingTaskGroup { group in
            group.addTask {
                await sharing.follow(every: Self.consentInterval, on: clock)
                // The batches end with the last of what was queued.
                queue.finish()
            }
            group.addTask {
                await Self.send(entries, through: sender, on: clock)
            }
        }
    }

    /// Sends the queued entries in batches until the queue ends or the task is cancelled.
    private static func send(_ entries: AsyncStream<RemoteLogEntry>, through sender: LogSender, on clock: AnyClock<Duration>) async {
        let batches = entries.batch(strategy: .either(.count(batchSize), .time(interval: batchInterval, clock: clock)))
        do {
            for try await batch in batches {
                await sender.send(batch)
            }
        } catch {
            // The batches end with an error only once the task is cancelled.
            return
        }
    }
}

extension Container {
    /// The clock the shipper asks for consent and gathers batches on.
    package static let remoteLoggingClock = Factory { AnyClock(ContinuousClock()) }

    // A client of no vendor by default, as a module's working default makes no request: every flag
    // reads its default, notice for the level. Cached: one client for the shipper's life.
    /// The feature flags the shipper reads its least severe level from, a ``RemoteLogLevel`` (the
    /// flag `remote-log-level`); the app registers the client its remote vendor answers.
    public static let remoteLoggingFlagClient = Factory(scope: .cached) { FlagClient(vendors: []) }
}
