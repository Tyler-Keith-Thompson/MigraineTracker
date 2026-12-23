import Foundation
import HTTPDestinations
import RESTServiceURLSession

// Traffluent's HTTPDestination sends through an HTTPTransport of the app's choosing; this one goes
// through the app's own HTTP client, so PostHog's requests share its session's settings, its
// logging and its tests' mocked transport. Rejected: Traffluent's URLSessionTransport, which would
// be a second HTTP client in the app with a seam no test could replace.
/// Traffluent's transport over RESTService: it sends each request through the client and returns
/// whatever response comes back, an error status included, as `HTTPDestination` decides what each
/// status means.
struct RESTServiceHTTPTransport: HTTPTransport {
    // Computed, so each transport resolves PostHog's in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.postHogTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func send(_ request: HTTPRequest, body: Data) async throws(HTTPTransportError) -> HTTPTransportResponse {
        guard let url = request.url else {
            throw .invalidRequest(reason: "no URL")
        }
        let headerFields = request.headerFields
        do {
            let response = try await restService.request(url, method: request.method, body: body) { sent in
                var sent = sent
                sent.headerFields.append(contentsOf: headerFields)
                // URLSession would otherwise send the languages the person reads, which PostHog
                // has no use for.
                sent.headerFields.setValue(try AcceptLanguage("en"))
                return sent
            }
            .execute()
            return HTTPTransportResponse(head: response.response, body: response.data)
        } catch let refusal as any HTTPError {
            // The client throws a 4xx or 5xx where a transport returns it, so its status and body
            // reach HTTPDestination as the server sent them.
            return HTTPTransportResponse(head: refusal.response ?? HTTPResponse(status: refusal.status), body: refusal.data ?? Data())
        } catch {
            throw HTTPTransportError(translating: error)
        }
    }
}

extension HTTPTransportError {
    // Conditions rather than a switch, so `just mutate` can plant a bug in each. The reasons name a
    // category alone, never the URL, as HTTPDestination logs them.
    /// What `HTTPDestination` should make of the client's `error`, an error status aside: a request
    /// that can't be sent is invalid, cancellation is cancellation, and anything else is no
    /// response, which it sends again.
    fileprivate init(translating error: any Error) {
        if error is CancellationError {
            self = .cancelled
        } else if let failure = error as? RESTServiceError, failure == .invalidRequest {
            self = .invalidRequest(reason: "RESTServiceError.invalidRequest")
        } else {
            self = .failed(reason: String(describing: error))
        }
    }
}

extension Container {
    // Cached: one URLSession, so every request shares its connection pool. Ephemeral, so nothing is
    // cached or kept on disk; TLS 1.2 at least, App Transport Security's floor, as PostHog doesn't
    // promise 1.3. A request gives up after 30 seconds without a byte and 60 in all, and
    // HTTPDestination sends it again.
    /// The transport requests to PostHog go over; tests register a `MockRESTServiceTransport`.
    package static let postHogTransport = Factory(scope: .cached) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return Container.RESTServiceURLSessionTransport()(URLSession(configuration: configuration))
    }
}
