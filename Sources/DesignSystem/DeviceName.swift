import SwiftUI
import UIKit

// One name for the device, read by every screen's words, rather than "this device" everywhere
// (vaguer for the older people the app is for) or a branch in each string. In the environment so
// the app sets it once at its root and a test sets the iPad's on the view it hosts; the words take
// it as a parameter, so they stay pure.
extension EnvironmentValues {
    /// What the screens' words call the device the app runs on, "iPhone" or "iPad", as in "this
    /// iPhone" or "Unlock your iPad".
    ///
    /// The app sets it at its root from the device's `UIUserInterfaceIdiom.deviceName`;
    /// "iPhone" until then.
    @Entry public var deviceName = "iPhone"
}

extension UIUserInterfaceIdiom {
    /// The name the screens' words give a device of this idiom: "iPad" for an iPad, "iPhone" for
    /// anything else.
    ///
    /// An iPad app on a Mac or an Apple Vision Pro reports the iPad's idiom, so it says "iPad" there
    /// too.
    public var deviceName: String {
        self == .pad ? "iPad" : "iPhone"
    }
}
