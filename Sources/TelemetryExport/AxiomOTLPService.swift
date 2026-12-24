import Afluent
import DependencyInjection
import Foundation
import Mockable
import RESTServiceURLSession

/// The two kinds of telemetry Axiom's OTLP endpoints take.
package enum OTLPSignal: Sendable, Equatable {
    /// An `ExportTraceServiceRequest`.
    case traces
    /// An `ExportMetricsServiceRequest`.
    case metrics
}

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104).
/// Axiom's OTLP/HTTP endpoints: traces and metrics posted to their datasets.
@Mockable
package protocol AxiomOTLPService: Sendable {
    /// Posts `body`, an OTLP export request of `signal`, to its endpoint and dataset of `otlp`, as
    /// work that runs when it is executed.
    ///
    /// - Parameters:
    ///   - body: The request in OTLP's protobuf encoding.
    ///   - signal: Whether it holds traces or metrics.
    ///   - otlp: The endpoints, datasets and token.
    /// - Returns: Work that ends once Axiom has taken the request, and throws RESTService's error
    ///   when it refused it, failed, or couldn't be reached after its retries, or
    ///   `CancellationError` when it was cancelled.
    func export(_ body: Data, signal: OTLPSignal, to otlp: AxiomOTLP) -> any AsynchronousUnitOfWork<Void>
}

// A POST, which RESTService retries only when told to: a request sent twice puts its spans in the
// dataset twice, which costs less than losing them. A 429 or 503 is waited out as Axiom asks, up to
// two minutes, inside one more try after a dropped connection, as RemoteLogging's ingest does; any
// other refusal ends the send, and the exporter keeps what it held for the next.
struct _AxiomOTLPService: AxiomOTLPService {
    // Axiom names the dataset in a header of its own for each signal; the metrics' differs.
    // Both literals are tokens of RFC 9110's field-name grammar, so HTTPField.Name never refuses
    // them and the force unwraps can't fire.
    private static let datasetField = HTTPField.Name("X-Axiom-Dataset")!
    private static let metricsDatasetField = HTTPField.Name("X-Axiom-Metrics-Dataset")!

    // Computed, so each service resolves the transport in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.otlpTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func export(_ body: Data, signal: OTLPSignal, to otlp: AxiomOTLP) -> any AsynchronousUnitOfWork<Void> {
        let token = otlp.token
        let (endpoint, field, dataset) = switch signal {
        case .traces: (AxiomOTLP.tracesEndpoint, Self.datasetField, otlp.tracesDataset)
        case .metrics: (AxiomOTLP.metricsEndpoint, Self.metricsDatasetField, otlp.metricsDataset)
        }
        return restService.post(endpoint, body: body) { request in
            var request = request
            request.headerFields.setValue(Authorization(try .bearer(token)))
            request.headerFields.setValue(try MediaType(type: "application", subtype: "x-protobuf"))
            request.headerFields[field] = dataset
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
    // after 30 seconds without a byte and 60 in all, and the exporter keeps what it held for the next.
    /// The transport requests to Axiom's OTLP endpoints go over; tests register a
    /// `MockRESTServiceTransport`.
    package static let otlpTransport = Factory(scope: .cached) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return Container.RESTServiceURLSessionTransport()(URLSession(configuration: configuration))
    }

    // Unique: the service holds only its client, which costs nothing to make.
    /// Axiom's OTLP endpoints; tests register a `MockAxiomOTLPService`, or resolve the real one over a
    /// mocked transport.
    package static let axiomOTLPService = Factory { _AxiomOTLPService() as AxiomOTLPService }
}
