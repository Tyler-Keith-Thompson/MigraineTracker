import Foundation

// A message of its own key rather than an empty one, so a later version can ask for something else.
/// The message the watch asks the iPhone for the newest ``PressureReport`` with.
package enum PressureReportRequest {
    /// The key the request is told by.
    private static let key = "pressureReportRequest"

    /// The message to send.
    package static let message: [String: Data] = [key: Data()]

    /// Whether `message` asks for the newest report.
    ///
    /// - Parameter message: What a watch session received.
    /// - Returns: `true` when it has the request's key.
    package static func isRequest(_ message: [String: Data]) -> Bool {
        message[key] != nil
    }
}
