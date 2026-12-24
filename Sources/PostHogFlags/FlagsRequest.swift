// Only what PostHog needs to evaluate: the project and the install's random identifier. No person
// or group properties, so no rule can target anything the person is, and GeoIP off, so PostHog
// doesn't look the request's address up to match rules on where they are.
/// The body of PostHog's `POST /flags?v=2`.
struct FlagsRequest: Encodable, Sendable {
    /// The project's public token.
    let apiKey: String
    /// The install's random identifier, the one its usage events carry.
    let distinctID: String
    /// Whether PostHog skips looking up where the request came from: always.
    let geoIPDisable = true

    // Package, so the tests read every member sent against the words Settings shows for each.
    package enum CodingKeys: String, CodingKey, CaseIterable {
        case apiKey = "api_key"
        case distinctID = "distinct_id"
        case geoIPDisable = "geoip_disable"
    }
}
