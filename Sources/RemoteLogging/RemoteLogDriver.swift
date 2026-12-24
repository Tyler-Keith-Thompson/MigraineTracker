import Foundation
import OSLogClient
import Synchronization

// A class, as OSLogClient hands polled entries to subclasses of its open LogDriver. Its state is
// one Mutex rather than an actor: OSLogClient calls processLog synchronously, once an entry, from
// its own actor, and a hop each entry would cost more than the lock.
/// The driver OSLogClient hands the app's log entries to: it queues for sending those at the
/// remote flag's level and above (notice unless the flag says info or debug) from the app's own
/// subsystems (never their on-device category), each with its composed message, only while the
/// person shares how they use the app, and none logged before they last turned sharing on.
final class RemoteLogDriver: LogDriver, @unchecked Sendable {
    /// The subsystem of this module's own loggers, whose entries are never queued, so a failed send
    /// it logs never makes another to send.
    static let ownSubsystem = "RemoteLogging"

    // A category rather than a subsystem, so a type keeps its module's subsystem and needs nothing
    // from this module: an `os.Logger(subsystem: "<Module>", category: "OnDevice")` beside its
    // `logger`. Rejected: a subsystem left out of the app's list, which a later edit to that list
    // could send without anyone noticing.
    /// The category of the app's loggers whose entries are never queued, at any level: messages that
    /// say something of the person's health and help only someone holding the device.
    static let onDeviceCategory = "OnDevice"

    private let subsystems: Set<String>
    private let context: RemoteLogContext
    private let isGranted: @Sendable () -> Bool
    private let minimumLevel: @Sendable () -> RemoteLogLevel
    private let queue: AsyncStream<RemoteLogEntry>.Continuation?
    /// When the person last turned sharing on, as the shipper saw it; `nil` while they don't share.
    private let sharingSince = Mutex<Date?>(nil)

    /// A driver that queues on `queue` the entries of `subsystems`, less this module's own.
    ///
    /// - Parameters:
    ///   - subsystems: The subsystems of the app's own loggers.
    ///   - context: The app's version, the system's version and the kind of device, sent with each
    ///     entry.
    ///   - isGranted: Whether the person shares how they use the app, asked for each entry.
    ///   - minimumLevel: The least severe level sent, asked for each entry of the app's own
    ///     subsystems below notice.
    ///   - queue: Where the entries to send go, oldest first.
    init(
        subsystems: Set<String>,
        context: RemoteLogContext,
        isGranted: @escaping @Sendable () -> Bool,
        minimumLevel: @escaping @Sendable () -> RemoteLogLevel,
        queue: AsyncStream<RemoteLogEntry>.Continuation
    ) {
        let sent = subsystems.subtracting([Self.ownSubsystem])
        self.subsystems = sent
        self.context = context
        self.isGranted = isGranted
        self.minimumLevel = minimumLevel
        self.queue = queue
        // OSLogClient composes the message only of an entry a filter lets through, so the system's
        // own entries, most of the process's, cost no more than a look at their subsystem.
        super.init(id: Self.ownSubsystem, logFilters: Set(sent.map { LogFilter.subsystem($0) }))
    }

    // LogDriver requires it; OSLogClient never makes a driver itself. One made this way queues
    // nothing, as it has no subsystems, no consent and nowhere to queue.
    required init(id: String, logFilters: Set<LogFilter>) {
        subsystems = []
        context = RemoteLogContext(appVersion: "", osVersion: "", deviceFamily: "")
        isGranted = { false }
        minimumLevel = { .notice }
        queue = nil
        super.init(id: id, logFilters: logFilters)
    }

    /// Queues entries logged at `date` or later, while the person shares.
    ///
    /// - Parameter date: When the person turned sharing on.
    func startSharing(at date: Date) {
        sharingSince.withLock { $0 = date }
    }

    /// Queues nothing until sharing is started again.
    func stopSharing() {
        sharingSince.withLock { $0 = nil }
    }

    /// Queues the entry for sending when it is at the flag's level or above, from one of the app's
    /// own subsystems in any category but ``onDeviceCategory``, logged since the person turned
    /// sharing on, and the person still shares.
    ///
    /// - Parameters:
    ///   - level: How severe the entry is.
    ///   - subsystem: The subsystem of the logger that made it.
    ///   - category: The category of the logger that made it.
    ///   - date: When it was made.
    ///   - message: Its message as the system's log composed it.
    func process(level: LogLevel, subsystem: String, category: String, date: Date, message: String) {
        guard subsystems.contains(subsystem),
              category != Self.onDeviceCategory,
              level.isSent(atLeast: minimumLevel),
              let since = sharingSince.withLock({ $0 }),
              date >= since,
              isGranted() else {
            return
        }
        queue?.yield(RemoteLogEntry(date: date, level: level, subsystem: subsystem, category: category, message: message, context: context))
    }

    // OSLogClient's override point differs by platform: the Mac's also carries the message's
    // components, its values among them, which are never read.
    #if os(macOS)
        override func processLog(
            level: LogLevel,
            subsystem: String,
            category: String,
            date: Date,
            message: String,
            components: [OSLogMessageComponent]
        ) {
            process(level: level, subsystem: subsystem, category: category, date: date, message: message)
        }
    #else
        override func processLog(level: LogLevel, subsystem: String, category: String, date: Date, message: String) {
            process(level: level, subsystem: subsystem, category: category, date: date, message: message)
        }
    #endif
}

extension LogDriver.LogLevel {
    // Conditions rather than a comparison of ranks, so `just mutate` can plant a bug in each. The
    // flag is asked only for an entry below notice, as those above go whatever it says.
    /// Whether entries of this level leave the device: notice, error and fault always, info once
    /// the flag says info or debug, debug once it says debug; an undefined level never.
    fileprivate func isSent(atLeast minimum: () -> RemoteLogLevel) -> Bool {
        if self == .notice || self == .error || self == .fault {
            return true
        }
        if self == .info {
            return minimum() != .notice
        }
        if self == .debug {
            return minimum() == .debug
        }
        return false
    }
}
