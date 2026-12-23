import Foundation

/// What is said of the app and the device with each log entry sent: the app's version, the system's
/// version and the kind of device, never its name, model or any identifier.
public struct RemoteLogContext: Sendable, Equatable {
    /// The app's version and build, such as "1.0 (42)".
    public let appVersion: String
    /// The system's name and version, such as "iOS 26.2".
    public let osVersion: String
    /// The kind of device: "iPhone", "iPad", "Apple Watch", "Mac" or "Other".
    public let deviceFamily: String

    /// A context of these values.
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

    /// The context of the running app on this device.
    public static var current: RemoteLogContext {
        RemoteLogContext(
            appVersion: Bundle.main.versionAndBuild,
            osVersion: "\(systemName) \(ProcessInfo.processInfo.operatingSystemVersion.dotted)",
            deviceFamily: deviceFamily(machine: machineIdentifier)
        )
    }

    // Read from the hardware's model identifier, as UIKit's idiom is read on the main actor alone
    // and the watch has none. Only the family's name leaves the device, never the model.
    /// The kind of device a hardware model identifier names: "iPhone17,3" is an iPhone, "iPad16,3" an
    /// iPad, "Watch7,1" an Apple Watch, and a Mac names its processor ("arm64", "x86_64") or itself.
    ///
    /// - Parameter machine: The hardware's model identifier, as `uname` gives it.
    /// - Returns: "iPhone", "iPad", "Apple Watch", "Mac" or "Other".
    static func deviceFamily(machine: String) -> String {
        if machine.hasPrefix("iPhone") {
            return "iPhone"
        }
        if machine.hasPrefix("iPad") {
            return "iPad"
        }
        if machine.hasPrefix("Watch") {
            return "Apple Watch"
        }
        if machine.hasPrefix("Mac") || machine == "arm64" || machine == "x86_64" {
            return "Mac"
        }
        return "Other"
    }

    /// The hardware's model identifier: the simulated device's in a simulator, `uname`'s machine
    /// elsewhere.
    private static var machineIdentifier: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var system = utsname()
        guard uname(&system) == 0 else { return "" }
        return withUnsafeBytes(of: system.machine) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
    }

    /// The name of the system the app was built for.
    private static var systemName: String {
        #if os(watchOS)
            "watchOS"
        #elseif os(iOS)
            "iOS"
        #elseif os(macOS)
            "macOS"
        #else
            "Other"
        #endif
    }
}

extension Bundle {
    /// The bundle's version and build, "1.0 (42)", or "unknown" for a bundle without a version.
    fileprivate var versionAndBuild: String {
        guard let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return "unknown"
        }
        guard let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
            return version
        }
        return "\(version) (\(build))"
    }
}

extension OperatingSystemVersion {
    /// The version as people write it: "26.2", or "26.2.1" with a patch.
    fileprivate var dotted: String {
        patchVersion == 0 ? "\(majorVersion).\(minorVersion)" : "\(majorVersion).\(minorVersion).\(patchVersion)"
    }
}
