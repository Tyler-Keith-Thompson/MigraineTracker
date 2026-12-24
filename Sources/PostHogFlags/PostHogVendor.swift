import Afluent
import Clocks
import DependencyInjection
public import FeatureFlags
public import Foundation
import os
import RESTServiceContent
import RESTServiceURLSession
import SharingRecord
import Synchronization
import UsageAnalytics

// A class, as ExperimentationService's vendors are: every holder of the vendor sees one set of
// flags and its evaluations. The flags sit behind a Mutex because `resolve` is synchronous, so an
// actor's hops would make it async; switch to an actor if resolving ever has to await. Changed keys
// go out through a PassthroughSubject, which fans each out to every listener subscribed at the time.
//
// PostHog's flags API rather than its Swift SDK: the SDK captures events, keeps a person and its
// flags on disk and reads the device, where this sends two identifiers and keeps nothing.
// Rejected: ExperimentationService's OFREP vendor, as PostHog doesn't speak OFREP.

/// A vendor that answers from the flags a PostHog project evaluates, only while the person shares
/// how they use the app.
///
/// The vendor asks PostHog's flags API (`POST {host}/flags?v=2`) for every flag at once, for the
/// install's random identifier, the one the person's usage events carry (UsageAnalytics'
/// `AnalyticsClient.anonymousID`), with GeoIP off and no person or group properties, and answers
/// from the last answer that succeeded, kept in memory alone. ``run(refreshingEvery:)`` asks again
/// on a schedule while the person shares, and nothing while they don't:
///
/// ```swift
/// let vendor = try PostHogVendor(projectToken: token, host: #URL("https://us.i.posthog.com"))
/// let flags = FlagClient(vendor: vendor)
/// Task { await vendor.run() }
/// ```
///
/// A multivariate flag that is on answers with its variant's key, for a flag whose values are named
/// as PostHog's variants are; any other flag answers with whether it is on. A flag PostHog doesn't
/// evaluate answers `nil`, so the client asks its next vendor or gives the default. Read a flag's
/// JSON payload with ``payload(of:as:)``.
///
/// Before the first answer, after failures with none, and from the moment the person stops
/// sharing, resolving throws `VendorError`, so a `FlagClient` gives every flag its default value;
/// ``status`` says why. After a failure with an answer kept, the vendor answers with it.
///
/// It sends through the `RESTService` client over `Container.postHogFlagsTransport`, gives up on a
/// request after 30 seconds on `Container.postHogFlagsClock`, sends once more after a dropped
/// connection (on RESTService's own clock), and reads the person's consent and identifier from
/// `Container.analyticsClient`, each resolved when it is made. Each request PostHog answers is
/// recorded, its body as it was sent, in `Container.sharingRecordStore`, resolved when the vendor is
/// made too (``SentFlagCheck`` reads one back).
public final class PostHogVendor: Vendor {
    private static let logger = Logger(subsystem: "PostHogFlags", category: "PostHogVendor")
    /// How often the person's consent is asked while the vendor runs.
    static let consentInterval: Duration = .seconds(10)
    /// How long the vendor waits after a failed evaluation before it asks again.
    static let retryInterval: Duration = .seconds(60)
    /// How long a request may take before it counts as unanswered.
    static let requestTimeout: Duration = .seconds(30)

    // Computed, so each vendor resolves the transport in the container it is made in.
    private static var restServiceConfiguration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.postHogFlagsTransport())
    }

    @ConstructorInjected(Container.RESTService, PostHogVendor.restServiceConfiguration)
    private var restService: any RESTService
    @ConstructorInjected(Container.postHogFlagsClock) private var clock: AnyClock<Duration>
    @ConstructorInjected(Container.analyticsClient) private var analytics: any AnalyticsClient
    // Resolved as the vendor is made, so the app registers the record's file store first.
    @ConstructorInjected(Container.sharingRecordStore) private var sharingRecord: SharingRecordStore
    private let endpoint: URL
    private let projectToken: String
    private let state = Mutex(FlagState())
    private let changedKeys = PassthroughSubject<String>()

    /// The name evaluations give as the source of the vendor's answers.
    public let name: String

    /// A vendor of the PostHog project of `projectToken` at `host`.
    ///
    /// It holds no flags until it runs: ``run(refreshingEvery:)``.
    ///
    /// - Parameters:
    ///   - projectToken: The project's token (`phc_...`): public, the key every PostHog client
    ///     ships in its app. Whitespace and newlines around it are trimmed off.
    ///   - host: The instance's URL, such as `https://us.i.posthog.com`; the vendor posts to its
    ///     `/flags?v=2`.
    ///   - name: The name evaluations give as the source of the vendor's answers.
    /// - Throws: ``PostHogFlagsSetupError/emptyProjectToken`` for an empty token,
    ///   ``PostHogFlagsSetupError/personalAPIKey`` for a personal API key, and
    ///   ``PostHogFlagsSetupError/invalidHost`` for a host that isn't a plain `https` URL of the
    ///   instance.
    public init(projectToken: String, host: URL, name: String = "PostHog") throws(PostHogFlagsSetupError) {
        let projectToken = projectToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !projectToken.isEmpty else {
            throw .emptyProjectToken
        }
        guard !projectToken.hasPrefix("phx_") else {
            throw .personalAPIKey
        }
        self.projectToken = projectToken
        endpoint = try host.postHogFlagsEndpoint
        self.name = name
    }

    // A released vendor's flags never change again, so `changes` ends rather than leaving
    // listeners suspended until their tasks are cancelled.
    deinit {
        changedKeys.send(completion: .finished)
    }

    /// Where the vendor's flags stand after its latest evaluation.
    public var status: Status {
        state.withLock { $0.status }
    }

    /// The key of each flag whose answer an evaluation, or the person no longer sharing, adds,
    /// changes or removes, from when an iterator is made, sorted within each change.
    public var changes: AnyAsyncSequence<String> {
        changedKeys.eraseToAnyAsyncSequence()
    }

    /// The flag `key`'s value from the last answer: a multivariate flag's variant as text, any other
    /// flag as whether it is on; `nil` when PostHog didn't evaluate it.
    ///
    /// The vendor evaluates for the install alone, so `context` is ignored.
    ///
    /// - Throws: `VendorError.notReady` when ``status`` is ``Status/notLoaded``, and
    ///   `VendorError.failed` when it is ``Status/failed(_:)``.
    /// - Complexity: O(1) on average.
    public func resolve(_ key: String, in context: EvaluationContext) throws(VendorError) -> FlagValue? {
        try state.withLock { state throws(VendorError) in try state.value(of: key) }
    }

    /// The flag `key`'s JSON payload as `type`, from the last answer.
    ///
    /// - Parameters:
    ///   - key: The flag's key.
    ///   - type: The type to read the payload as.
    /// - Returns: The payload, or `nil` when the flag has none, PostHog didn't evaluate it, or the
    ///   vendor doesn't answer (see ``status``).
    /// - Throws: `TypeMismatch` when the payload isn't of a shape `type` holds.
    /// - Complexity: O(*n*) in the size of the payload.
    public func payload<Payload: FlagValueConvertible>(of key: String, as type: Payload.Type) throws(TypeMismatch) -> Payload? {
        guard let payload = state.withLock({ $0.payload(of: key) }) else {
            return nil
        }
        return try Payload(flagValue: payload)
    }

    /// Asks PostHog for the flags while the person shares how they use the app, until the task
    /// running it is cancelled.
    ///
    /// The person's consent is asked at once and every 10 seconds. While they share, the flags are
    /// asked for at once, again every `interval`, a minute after a failure, and at once under a new
    /// identifier after they opt out and in again. While they don't, nothing is sent; once they
    /// stop, every flag is forgotten, so each reads its default, and an answer still on its way
    /// is dropped.
    ///
    /// - Parameter interval: How long from one evaluation that succeeded to the next.
    public func run(refreshingEvery interval: Duration = .seconds(15 * 60)) async {
        let analytics = analytics
        let clock = clock
        var schedule = RefreshSchedule()
        await check(analytics, on: clock, &schedule, interval: interval)
        // The timer ends once the task is cancelled.
        for await _ in TimerSequence.publish(every: Self.consentInterval, clock: clock) {
            await check(analytics, on: clock, &schedule, interval: interval)
        }
    }

    /// Asks for the flags when the person shares and they are due, or forgets them once the person
    /// stopped sharing.
    private func check(
        _ analytics: any AnalyticsClient,
        on clock: AnyClock<Duration>,
        _ schedule: inout RefreshSchedule,
        interval: Duration
    ) async {
        guard let anonymousID = analytics.anonymousID else {
            if schedule.isSharing {
                forget()
                schedule = RefreshSchedule()
            }
            return
        }
        let now = clock.now
        guard schedule.isDue(for: anonymousID, at: now) else {
            return
        }
        do {
            try await refresh(for: anonymousID).execute()
            schedule.evaluated(for: anonymousID, next: now.advanced(by: interval))
        } catch {
            // Logged where it was recorded; cancellation ends the run with the timer.
            schedule.evaluated(for: anonymousID, next: now.advanced(by: Self.retryInterval))
        }
    }

    /// A unit of work that asks PostHog for every flag for `anonymousID`, and takes the answer.
    ///
    /// Nothing is sent until the work runs, and each run sends again. The keys whose answers
    /// change go out through ``changes``. An answer that lands after the flags were forgotten is
    /// dropped.
    ///
    /// - Parameter anonymousID: The install's identifier, PostHog's distinct ID.
    /// - Returns: The work. It throws ``Failure`` when PostHog's answer gives no flags, which
    ///   ``status`` reports too, and `CancellationError` when it is cancelled, which changes
    ///   nothing.
    package func refresh(for anonymousID: UUID) -> some AsynchronousUnitOfWork<Void> {
        let restService = restService
        let clock = clock
        let endpoint = endpoint
        let sharingRecord = sharingRecord
        let request = FlagsRequest(apiKey: projectToken, distinctID: anonymousID.uuidString)
        return DeferredTask { [self] in
            state.withLock { $0.generation }
        }
        .flatMap { generation in
            Self.outcome(of: request, through: restService, to: endpoint, on: clock, recordingIn: sharingRecord)
                .map { (outcome: $0, generation: generation) }
        }
        .tryMap { [self] answer in
            try record(answer.outcome, sentIn: answer.generation)
        }
    }

    /// Forgets every flag, so each reads its default, and drops any answer still on its way.
    package func forget() {
        let held = state.withLock { $0.forget() }
        Self.logger.info("Forgot the flags")
        for key in held {
            changedKeys.send(key)
        }
    }

    /// Sends `request` and gives what it came to, recording it in `sharingRecord` once PostHog
    /// answers.
    private static func outcome(
        of request: FlagsRequest,
        through restService: any RESTService,
        to endpoint: URL,
        on clock: AnyClock<Duration>,
        recordingIn sharingRecord: any SharingRecordStore
    ) -> some AsynchronousUnitOfWork<Outcome> {
        // Encoded once, so the record holds the very bytes sent: JSONEncoder doesn't promise one
        // order of keys from one encoding to the next.
        DeferredTask { try JSONEncoder().encode(request) }
            .flatMap { body in
                // A POST that changes nothing on PostHog's side, so sending it again is safe.
                restService.post(endpoint, body: body) { sent in
                    var sent = sent
                    sent.headerFields.setValue(try MediaType(type: "application", subtype: "json"))
                    // URLSession would otherwise send the languages the person reads, which
                    // PostHog has no use for.
                    sent.headerFields.setValue(try AcceptLanguage("en"))
                    return sent
                }
                // Erased, as the operators on an existential unit of work give existentials.
                .eraseToAnyUnitOfWork()
                .retryTransportFailures(retryingNonIdempotentMethods: true)
                // Inside the timeout, so an answer that came is recorded whatever the timer does
                // meanwhile.
                .flatMap { response in
                    DeferredTask {
                        await record(body, in: sharingRecord)
                        return response
                    }
                }
            }
        .timeout(requestTimeout, clock: clock)
        .tryMap { response in
            let answer = try JSONDecoder().decode(FlagsResponse.self, from: response)
            return answer.isQuotaLimited
                ? Outcome.failed(.quotaLimited)
                : Outcome.evaluated(answer.evaluated, isPartial: answer.isPartial)
        }
        .catch { error in
            DeferredTask { Outcome.failed(try PostHogVendor.Failure(error)) }
        }
    }

    // Once PostHog answered, a 2xx whatever its body holds (a refusal throws before this), as the
    // request reached it. In a task of its own, which the evaluation's cancellation
    // doesn't reach: the request went, so the record keeps it. A failure is logged and changes
    // nothing of the flags. Each item's identifier is drawn at random, as each request is its own.
    /// Records the request sent as `json`, which PostHog answered, waiting for the record to keep it.
    private static func record(_ json: Data, in sharingRecord: any SharingRecordStore) async {
        let item = SharedItem(destination: .postHog, kind: .flagCheck, sentAt: Date(), json: json)
        await Task {
            do {
                try await sharingRecord.record([item]).execute()
            } catch {
                logger.notice("Recording what PostHog answered failed: \(String(describing: error), privacy: .public)")
            }
        }.value
    }

    private func record(_ outcome: Outcome, sentIn generation: Int) throws(Failure) {
        let changed: [String]
        do {
            changed = try state.withLock { state throws(Failure) in try state.record(outcome, sentIn: generation) }
        } catch {
            if case .stale = status {
                Self.logger.notice("The flags couldn't be evaluated; answering with the last: \(String(describing: error), privacy: .public)")
            } else {
                Self.logger.notice("The flags couldn't be evaluated; every flag reads its default: \(String(describing: error), privacy: .public)")
            }
            throw error
        }
        Self.logger.debug("Evaluated the flags, \(changed.count, privacy: .public) changed")
        for key in changed {
            changedKeys.send(key)
        }
    }
}

extension URL {
    /// The flags endpoint of the PostHog instance at this URL: its path, then `/flags`, asking for
    /// the second version of the answer.
    ///
    /// - Throws: ``PostHogFlagsSetupError/invalidHost`` for a URL that isn't `https`, has no host
    ///   name, has a user name or password, a query or fragment, or a path whose last component is
    ///   `flags`.
    fileprivate var postHogFlagsEndpoint: URL {
        get throws(PostHogFlagsSetupError) {
            guard var components = URLComponents(url: self, resolvingAgainstBaseURL: true),
                  components.scheme?.lowercased() == "https",
                  components.percentEncodedHost?.isEmpty == false,
                  components.percentEncodedUser == nil,
                  components.percentEncodedPassword == nil,
                  components.percentEncodedQuery == nil,
                  components.percentEncodedFragment == nil
            else {
                throw .invalidHost
            }
            var path = components.percentEncodedPath
            while path.hasSuffix("/") {
                path.removeLast()
            }
            // The endpoint passed as the host would post to `/flags/flags`.
            guard path.split(separator: "/").last != "flags" else {
                throw .invalidHost
            }
            components.percentEncodedPath = path + "/flags"
            components.percentEncodedQuery = "v=2"
            guard let endpoint = components.url else { throw .invalidHost }
            return endpoint
        }
    }
}
