import RemoteLogging
import SharingRecord
import UsageAnalytics

// Here, where the module imports both readers, rather than in SharingRecord, which knows neither
// the events nor the log lines.
extension SharedItem {
    /// What the item is, as a person would say it: the event or the line in plain words.
    var plainName: String {
        switch kind {
        case .usageEvent: SentUsageEvent(self).plainName
        case .logLine: SentLogLine(self).plainName
        }
    }

    /// Each member sent, with its value and what it means.
    var fields: [SharedField] {
        switch kind {
        case .usageEvent: SentUsageEvent(self).fields
        case .logLine: SentLogLine(self).fields
        }
    }
}
