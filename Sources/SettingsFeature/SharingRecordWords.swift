/// The words of the record of what Headfront shared.
enum SharingRecordWords {
    // What it lists must match UsageAnalytics' events, what RemoteLogging sends, TelemetryExport's
    // exports and PostHogFlags' checks, as AnalyticsSection's words do, and SharingRecordRetention's
    // caps: the performance data keeps its newest 200, the flag checks a month at their schedule.
    /// What the page lists, and what is never sent.
    static func summary(deviceName: String) -> String {
        """
        What this \(deviceName) sent in the last 30 days: usage events and feature flag checks to \
        PostHog, and errors and the latest 200 timing reports to Axiom. Never your migraines, what came \
        before them, the weather, your location, your Health data or your risk. This record stays on \
        this \(deviceName). Crash reports to Sentry aren't listed.
        """
    }

    // Performance data goes as OTLP protobuf, so the record holds its values written as JSON.
    /// What an item of performance data's page says of how it was sent.
    static let notAsSent = """
        Sent to Axiom in OpenTelemetry's binary format, so these are the values it held, written out \
        here. The bytes sent aren't shown.
        """

    /// What sharing on means now.
    static func on(deviceName: String) -> String {
        "On. What goes from this \(deviceName) from now is added here as it's sent."
    }

    // Strictly true for both destinations: what waited to go is dropped, and a send under way is
    // stopped, but a request already on its way can't be called back.
    /// What sharing off means now.
    static let off = """
        Off, so nothing new is sent and what was waiting is dropped. A send already under way when it went off \
        can still arrive. What was sent before stays listed here for 30 days.
        """

    /// What the anonymous ID is.
    static let anonymousID = """
        Every usage event and feature flag check goes under this ID, drawn at random on this device. A \
        new one isn't linked to this one.
        """

    /// What the page says once the person started a new ID.
    static let newAnonymousID = "New anonymous ID started"

    /// What the page says while sharing is off, with no ID.
    static let noAnonymousID = "None while sharing is off. A new one is drawn at random when you turn it on."

    /// What the delete step asks.
    static let deleteQuestion = """
        Delete this record from this device? What was already sent stays with PostHog and Axiom.
        """

    /// What the list says once the person deleted the record.
    static let deleted = "Record deleted"

    /// What a deletion that failed says.
    static let deleteFailed = "That wasn't deleted. Try again."

    /// What the list says while it is read.
    static let checking = "Checking…"

    /// What the list says when the record can't be read.
    static let cannotRead = "The record can't be read right now. Try again once this device is unlocked."

    /// What the list says with nothing in it.
    static let empty = "Nothing was sent in the last 30 days."

    /// What the list says when the filter leaves nothing.
    static let emptyFilter = "Nothing of this kind was sent in the last 30 days."
}
