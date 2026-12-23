/// Why ``PostHogDestination`` couldn't be made.
public enum PostHogSetupError: Error, Sendable, Hashable {
    /// The project token is empty, or only whitespace.
    case emptyProjectToken
    /// The token is a personal API key (`phx_...`), which reads and changes the whole
    /// organization's data and must never ship in an app, not a project token (`phc_...`).
    case personalAPIKey
    /// The host isn't an `https` URL with a host name and no user name, password, query or
    /// fragment, or its path ends in `batch`, as the endpoint's does.
    case invalidHost
    /// The tracking plan of the app's events can't be built, so no event could be read.
    case invalidTrackingPlan
}
