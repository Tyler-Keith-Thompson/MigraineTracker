import Clocks
import DependencyInjection
import Foundation
import RESTServiceURLSession

// Named after the module rather than `clock` or `transport`, as UsageAnalytics' PostHog destination
// has factories of its own and the app may name a bare `Container.clock`.
extension Container {
    // Cached: one URLSession, so every request shares its connection pool. Ephemeral, so nothing is
    // cached or kept on disk, no cookie either; TLS 1.2 at least, App Transport Security's floor, as
    // PostHog doesn't promise 1.3. A request gives up after 30 seconds without a byte and 60 in all,
    // and the vendor asks again a minute later.
    /// The transport requests for PostHog's flags go over; tests register a
    /// `MockRESTServiceTransport`.
    package static let postHogFlagsTransport = Factory(scope: .cached) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return Container.RESTServiceURLSessionTransport()(URLSession(configuration: configuration))
    }

    /// The clock a ``PostHogVendor`` asks for consent on, times its requests out on and schedules
    /// its evaluations by; a `ContinuousClock` by default.
    package static let postHogFlagsClock = Factory { AnyClock(ContinuousClock()) }
}
