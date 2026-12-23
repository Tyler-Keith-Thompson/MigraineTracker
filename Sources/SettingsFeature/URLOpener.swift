import DependencyInjection
import Foundation
import Mockable
import UIKit

// A seam of its own rather than SwiftUI's openURL: the Health app's button shows only where its URL
// can be opened, which openURL can't say, and one seam for both lets a test pin the URL without
// opening anything. Async, as UIApplication's calls are the main actor's while the seam is Sendable.
/// Opens another app, or this app's page in the Settings app, by URL.
@Mockable
package protocol URLOpener: Sendable {
    /// Whether an app on this device opens `url`.
    ///
    /// - Parameter url: The URL to check.
    /// - Returns: `true` when opening it would show an app; `false` for a scheme no app here takes or
    ///   the app doesn't declare.
    func canOpen(_ url: URL) async -> Bool

    /// Opens `url` in the app that takes it, leaving this one.
    ///
    /// - Parameter url: The URL to open.
    func open(_ url: URL) async
}

struct _URLOpener: URLOpener {
    // A scheme of another app answers true only when Info.plist lists it under
    // LSApplicationQueriesSchemes, as the app's lists x-apple-health.
    func canOpen(_ url: URL) async -> Bool {
        await MainActor.run { UIApplication.shared.canOpenURL(url) }
    }

    func open(_ url: URL) async {
        await MainActor.run { UIApplication.shared.open(url) }
    }
}

extension Container {
    /// What the settings open the Settings app and the Health app with, for the person to remove
    /// Headfront's access there.
    ///
    /// Tests register a `MockURLOpener`.
    package static let settingsURLOpener = Factory { _URLOpener() as URLOpener }
}
