#if canImport(UIKit) && os(iOS)
    import UIKit
#endif
import Foundation

/// What kind of device one of the person's devices is, as it names itself to the others.
package enum DeviceKind: String, Sendable {
    case iPhone = "iPhone"
    case iPad = "iPad"
    case mac = "Mac"
    /// A platform the app names no kind for.
    case other = "Other"

    // On the main actor, where UIKit answers which idiom the app runs in.
    /// The kind of device this process runs on.
    @MainActor
    package static var current: DeviceKind {
        #if os(macOS) || targetEnvironment(macCatalyst)
            .mac
        #elseif canImport(UIKit) && os(iOS)
            if ProcessInfo.processInfo.isiOSAppOnMac {
                .mac
            } else if UIDevice.current.userInterfaceIdiom == .pad {
                .iPad
            } else {
                .iPhone
            }
        #else
            .other
        #endif
    }
}
