import Afluent
import DependencyInjection
import Foundation
import Mockable
import RESTServiceContent
import RESTServiceURLSession

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104).
/// Axiom's ingest API: log entries posted to a dataset.
@Mockable
package protocol AxiomIngestService: Sendable {
    /// Posts `entries` to `ingest`'s dataset, as work that runs when it is executed.
    ///
    /// - Parameters:
    ///   - entries: The entries, oldest first; never empty.
    ///   - ingest: The dataset's endpoint and the token that may write to it.
    /// - Returns: Work that ends once Axiom has taken the entries, and throws RESTService's error
    ///   when it refused them, failed, or couldn't be reached after its retries, or
    ///   `CancellationError` when it was cancelled.
    func ingest(_ entries: [RemoteLogEntry], into ingest: AxiomIngest) -> any AsynchronousUnitOfWork<Void>
}

// A POST, which RESTService retries only when told to: a repeated batch puts its entries in the
// dataset twice, which costs a log search less than losing them. A 429 or 503 is waited out as
// Axiom asks, up to two minutes, inside one more try after a dropped connection; any other refusal
// ends the send, and the shipper keeps the entries for its next one.
struct _AxiomIngestService: AxiomIngestService {
    // Computed, so each service resolves the transport in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.axiomTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func ingest(_ entries: [RemoteLogEntry], into ingest: AxiomIngest) -> any AsynchronousUnitOfWork<Void> {
        let token = ingest.token
        return restService.post(ingest.endpoint, body: entries, encoder: JSONEncoder()) { request in
            var request = request
            request.headerFields.setValue(Authorization(try .bearer(token)))
            // URLSession would otherwise send the languages the person reads, which Axiom has no
            // use for.
            request.headerFields.setValue(try AcceptLanguage("en"))
            return request
        }
        .respondToRateLimiting(
            fallback: { ExponentialBackoffStrategy(initialDelay: .seconds(1), maxDelay: .seconds(60), jitter: .full()) },
            maximumWait: .seconds(120),
            retryingNonIdempotentMethods: true
        )
        .retryTransportFailures(retryingNonIdempotentMethods: true)
        .map { _ in }
    }
}

extension Container {
    // Cached: one URLSession, so every request shares its connection pool. Ephemeral, so nothing is
    // cached or kept on disk; TLS 1.2 at least, App Transport Security's floor. A request gives up
    // after 30 seconds without a byte and 60 in all, and the shipper keeps its entries for the next.
    /// The transport requests to Axiom go over; tests register a `MockRESTServiceTransport`.
    package static let axiomTransport = Factory(scope: .cached) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return Container.RESTServiceURLSessionTransport()(URLSession(configuration: configuration))
    }

    // Unique: the service holds only its client, which costs nothing to make.
    /// Axiom's ingest API; tests register a `MockAxiomIngestService`, or resolve the real one over a
    /// mocked transport.
    package static let axiomIngestService = Factory { _AxiomIngestService() as AxiomIngestService }
}
