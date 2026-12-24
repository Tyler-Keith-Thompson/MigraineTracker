public import Afluent
import Clocks
import DependencyInjection
public import Events
public import Foundation
import HTTPDestinations
import Instrumentation
import SharingRecord
import TrackingPlans

/// The destination that sends the records of the events the person consented to to a PostHog
/// project, every event anonymous.
///
/// Each record goes to the project's `/batch/` as PostHog's batch capture takes it, under the
/// install's random identifier, drawn again once the person opts out, never under their name,
/// account, device or location: PostHog makes no person profile of it and adds no location. The
/// app registers it as the server the client delivers to:
///
/// ```swift
/// let postHog = try PostHogDestination(projectToken: token, host: #URL("https://us.i.posthog.com"))
/// Container.analyticsServerDestination.register { postHog }
/// ```
///
/// A batch PostHog doesn't answer, or answers with a 5xx, 408 or 429, is sent again, waiting 1
/// second, then twice as long each time up to a minute, until it arrives, so the client's record
/// store keeps it meanwhile. One PostHog refuses with any other status, and a record it can't
/// encode, is dropped and logged. Each event PostHog takes is recorded as it was sent in the record
/// of what was shared (`Container.sharingRecordStore`, resolved as the destination is made).
public struct PostHogDestination: AnalyticsDestination {
    private let destination: HTTPDestination<RESTServiceHTTPTransport, PostHogBatchEncoder>

    /// A destination of the PostHog project of `projectToken` at `host`.
    ///
    /// - Parameters:
    ///   - projectToken: The project's token (`phc_...`): public, write-only, the key every
    ///     PostHog client ships in its app. Whitespace and newlines around it are trimmed off.
    ///   - host: The instance's URL, such as `https://us.i.posthog.com`; the destination posts to
    ///     its `/batch/`.
    /// - Throws: ``PostHogSetupError/emptyProjectToken`` for an empty token,
    ///   ``PostHogSetupError/personalAPIKey`` for a personal API key,
    ///   ``PostHogSetupError/invalidHost`` for a host that isn't a plain `https` URL of the
    ///   instance, and ``PostHogSetupError/invalidTrackingPlan`` when the app's events don't make a
    ///   tracking plan.
    public init(projectToken: String, host: URL) throws(PostHogSetupError) {
        let projectToken = projectToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !projectToken.isEmpty else {
            throw .emptyProjectToken
        }
        guard !projectToken.hasPrefix("phx_") else {
            throw .personalAPIKey
        }
        let plan: TrackingPlan
        do {
            // Every event the app links (DiscoveredEvent.all), Traffluent's own included.
            plan = try TrackingPlan()
        } catch {
            throw .invalidTrackingPlan
        }
        destination = HTTPDestination(
            endpoint: try host.postHogBatchEndpoint,
            // PostHog reads no trace context, so none is sent to it.
            instrument: NoOpInstrument(),
            transport: RESTServiceHTTPTransport(),
            encoder: PostHogBatchEncoder(
                projectToken: projectToken,
                plan: plan,
                anonymousID: AnonymousID(),
                sharingRecord: _sharingRecord.wrappedValue
            ),
            clock: _clock.wrappedValue
        )
        // Read, so the reports don't wait in memory for ever: HTTPDestination has logged each drop
        // at error level already. The sequence ends once every copy of the destination is gone.
        let reports = destination.dropReports
        Task {
            for await _ in reports {}
        }
    }

    @ConstructorInjected(Container.analyticsClock) private var clock: AnyClock<Duration>
    // Resolved as the destination is made, so the app registers the record's file store first.
    @ConstructorInjected(Container.sharingRecordStore) private var sharingRecord: SharingRecordStore

    public func receive(_ batch: [EventRecord]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { [destination] in
            // Returns once the batch is delivered or dropped, or the delivery is cancelled.
            await destination.receive(batch)
        }
    }
}

extension URL {
    /// The batch capture endpoint of the PostHog instance at this URL: its path, then `/batch/`.
    ///
    /// - Throws: ``PostHogSetupError/invalidHost`` for a URL that isn't `https`, has no host name,
    ///   has a user name or password, a query or fragment, or a path whose last component is
    ///   `batch`.
    fileprivate var postHogBatchEndpoint: URL {
        get throws(PostHogSetupError) {
            guard var components = URLComponents(url: self, resolvingAgainstBaseURL: true),
                  components.scheme?.lowercased() == "https",
                  components.percentEncodedHost?.isEmpty == false,
                  components.percentEncodedUser == nil,
                  components.percentEncodedQuery == nil,
                  components.percentEncodedFragment == nil
            else {
                throw .invalidHost
            }
            var path = components.percentEncodedPath
            while path.hasSuffix("/") {
                path.removeLast()
            }
            // The endpoint passed as the host would post to `/batch/batch/`, which PostHog
            // answers with 404, dropping every batch.
            guard path.split(separator: "/").last != "batch" else {
                throw .invalidHost
            }
            components.percentEncodedPath = path + "/batch/"
            guard let endpoint = components.url else { throw .invalidHost }
            return endpoint
        }
    }
}
