/// What is said of the app and the device with every span and metric sent: the app's version, the
/// system's version and the kind of device, never its name, model or any identifier.
public struct TelemetryResource: Sendable, Equatable {
    /// The app's version and build, such as "1.0 (42)".
    public let appVersion: String
    /// The system's name and version, such as "iOS 26.2".
    public let osVersion: String
    /// The kind of device: "iPhone", "iPad", "Apple Watch", "Mac" or "Other".
    public let deviceFamily: String

    /// A resource of these values.
    ///
    /// - Parameters:
    ///   - appVersion: The app's version and build.
    ///   - osVersion: The system's name and version.
    ///   - deviceFamily: The kind of device.
    public init(appVersion: String, osVersion: String, deviceFamily: String) {
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.deviceFamily = deviceFamily
    }
}
