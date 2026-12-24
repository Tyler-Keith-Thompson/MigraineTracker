import Afluent
import Foundation
import RESTServiceContent
import RESTServiceURLSession

extension PostHogVendor {
    /// Why an evaluation got no flags from PostHog.
    public enum Failure: Error, Hashable, Sendable {
        /// PostHog refused the project token (401 or 403).
        case unauthorized
        /// PostHog asked for fewer requests (429).
        case rateLimited
        /// The project has used its flag requests for the period, so PostHog evaluated none.
        case quotaLimited
        /// PostHog failed to evaluate (a 5xx status).
        case serverError
        /// PostHog answered with another status, such as 404 for a host that isn't PostHog's.
        case unexpectedStatus
        /// The answer isn't PostHog's flags: not JSON, or no `flags` object.
        case malformedResponse
        /// No answer came back in time, such as when the device is offline.
        case unreachable
    }
}

extension PostHogVendor.Failure {
    // Conditions rather than a switch, so `just mutate` can plant a bug in each.
    /// Why a request that threw `error` got no flags.
    ///
    /// - Throws: `CancellationError` when `error` is one, which is no failure of PostHog's.
    init(_ error: any Error) throws(CancellationError) {
        if error is CancellationError {
            throw CancellationError()
        }
        if let refusal = error as? any HTTPError {
            let code = refusal.status.code
            if code == 401 || code == 403 {
                self = .unauthorized
            } else if code == 429 {
                self = .rateLimited
            } else if code >= 500 {
                self = .serverError
            } else {
                self = .unexpectedStatus
            }
        } else if error is ContentDecodingError {
            self = .malformedResponse
        } else {
            // A transport's failure, the request's time running out, or anything else that left
            // no answer to read.
            self = .unreachable
        }
    }
}
