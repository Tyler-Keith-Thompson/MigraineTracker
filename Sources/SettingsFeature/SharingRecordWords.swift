/// The words of the record of what Headfront shared.
enum SharingRecordWords {
    // What it lists must match UsageAnalytics' events and what RemoteLogging sends, as
    // AnalyticsSection's words do.
    /// What the page lists, and what is never sent.
    static func summary(deviceName: String) -> String {
        """
        Every usage event and every note of what went wrong that went from this \(deviceName) in the last 30 \
        days, exactly as it was sent: the events to PostHog, the notes to Axiom. Never your migraines or other \
        pain, what came before them, the air pressure, your location, your Health data or your risk. This \
        record stays on this \(deviceName), sealed, and is never synced. Crash reports to Sentry aren't listed.
        """
    }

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
        Every usage event goes under this ID, drawn at random on this device. A new one isn't linked to \
        this one.
        """

    /// What the page says while sharing is off, with no ID.
    static let noAnonymousID = "None while sharing is off. A new one is drawn at random when you turn it on."

    /// What the delete step asks.
    static let deleteQuestion = """
        Delete this record from this device? What was already sent stays with PostHog and Axiom.
        """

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
