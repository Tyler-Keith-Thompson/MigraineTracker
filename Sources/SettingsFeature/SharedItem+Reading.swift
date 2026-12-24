import PostHogFlags
import RemoteLogging
import SharingRecord
import TelemetryExport
import UsageAnalytics

// Here, where the module imports every reader, rather than in SharingRecord, which knows none of
// what the items hold.
extension SharedItem {
    /// What the item is, as a person would say it: the event, the line, the export or the check in
    /// plain words.
    var plainName: String {
        switch kind {
        case .usageEvent: SentUsageEvent(self).plainName
        case .logLine: SentLogLine(self).plainName
        case .performanceData: SentPerformanceData(self).plainName
        case .flagCheck: SentFlagCheck(self).plainName
        }
    }

    /// Each member sent, with its value and what it means.
    var fields: [SharedField] {
        switch kind {
        case .usageEvent: SentUsageEvent(self).fields
        case .logLine: SentLogLine(self).fields
        case .performanceData: SentPerformanceData(self).fields
        case .flagCheck: SentFlagCheck(self).fields
        }
    }
}
