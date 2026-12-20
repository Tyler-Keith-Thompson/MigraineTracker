import DependencyInjection
import UsageAnalytics

// A holder rather than the app's own injected property: the app's @ConstructorInjected properties
// resolve before its init() runs, so before it registers the client's record store and
// destination. Made in init() after them, it resolves the client they built.
/// Usage analytics' client, resolved as the app's init() makes it.
struct AppAnalytics {
    @ConstructorInjected(Container.analyticsClient) var client: AnalyticsClient
}
