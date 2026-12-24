import Foundation
import OSLogClient

/// One log entry as it is sent to Axiom: its time, level, logger and composed message, with the
/// app's version, the system's version and the kind of device. Nothing else.
package struct RemoteLogEntry: Sendable, Equatable, Encodable {
    /// When the entry was made; Axiom files it under this time (`_time`).
    package let time: Date
    /// How severe the entry is.
    package let level: LogDriver.LogLevel
    /// The subsystem of the logger that made it.
    package let subsystem: String
    /// The category of the logger that made it.
    package let category: String
    /// The message as the system's log composed it: a value the code logged as public in place, any
    /// other as `<private>`.
    package let message: String
    /// The app's version and build.
    package let appVersion: String
    /// The system's name and version.
    package let osVersion: String
    /// The kind of device.
    package let deviceFamily: String

    /// The entry sent for one the system's log holds, made in the app and on the device `context`
    /// describes.
    ///
    /// - Parameters:
    ///   - date: When the entry was made.
    ///   - level: How severe it is.
    ///   - subsystem: The subsystem of the logger that made it.
    ///   - category: The category of the logger that made it.
    ///   - message: Its message as the system's log composed it.
    ///   - context: The app's version, the system's version and the kind of device.
    package init(
        date: Date,
        level: LogDriver.LogLevel,
        subsystem: String,
        category: String,
        message: String,
        context: RemoteLogContext
    ) {
        time = date
        self.level = level
        self.subsystem = subsystem
        self.category = category
        self.message = message
        appVersion = context.appVersion
        osVersion = context.osVersion
        deviceFamily = context.deviceFamily
    }

    // Package, so the tests read every member sent against the words Settings shows for each.
    package enum CodingKeys: String, CodingKey, CaseIterable {
        case time = "_time"
        case level
        case subsystem
        case category
        case message
        case appVersion
        case osVersion
        case deviceFamily
    }

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // RFC 3339 with milliseconds, which Axiom reads as the event's time; JSONEncoder's own
        // ISO 8601 strategy drops the fraction.
        try container.encode(time.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), forKey: .time)
        try container.encode(level.rawValue, forKey: .level)
        try container.encode(subsystem, forKey: .subsystem)
        try container.encode(category, forKey: .category)
        try container.encode(message, forKey: .message)
        try container.encode(appVersion, forKey: .appVersion)
        try container.encode(osVersion, forKey: .osVersion)
        try container.encode(deviceFamily, forKey: .deviceFamily)
    }
}
