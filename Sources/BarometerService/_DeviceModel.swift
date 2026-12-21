import Foundation

// UIDevice's userInterfaceIdiom would say the same in a universal app, but it is main-actor
// isolated, and the barometer service is asked from anywhere: readings() starts on whatever
// thread iterates them. Reading it once on the main actor at launch and registering the answer
// would make a constant a dependency. The model identifier (uname's machine, "iPad13,4") is read
// on any thread, and names the hardware even where an iPhone-only build runs on an iPad, whose
// idiom says phone. A simulator's names the Mac's processor, and the simulator has no barometer.
struct _DeviceModel: DeviceModel {
    var isIPad: Bool {
        Self.runsOnAMac || Self.machine.hasPrefix("iPad")
    }

    /// Whether this is an iPad app on a Mac (Mac Catalyst or Designed for iPad), where Foundation
    /// says so; a Mac's own processes aren't.
    private static var runsOnAMac: Bool {
        #if canImport(Darwin)
            ProcessInfo.processInfo.isMacCatalystApp
        #else
            false
        #endif
    }

    /// The hardware's model identifier, such as "iPad13,4" or "iPhone15,2"; empty if the system
    /// doesn't say.
    private static var machine: String {
        var system = utsname()
        guard uname(&system) == 0 else { return "" }
        return withUnsafeBytes(of: system.machine) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
    }
}
