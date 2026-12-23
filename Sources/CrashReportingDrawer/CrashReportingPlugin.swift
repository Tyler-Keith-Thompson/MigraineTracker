import DebugDrawer
import SwiftUI

// The model holds the crash reporter with `@ConstructorInjected`, so the plugin resolves it as it is
// made, from the composition root.
/// The debug drawer's Send a test crash report entry: a non-fatal error named by the time it was
/// sent, through the app's crash reporter, to check that reports reach Sentry.
///
/// Make the plugin from the composition root, in debug builds only, so a release build links none
/// of it:
///
/// ```swift
/// #if DEBUG
///     DebugDrawer.shared.registerGlobal(CrashReportingPlugin())
/// #endif
/// ```
public struct CrashReportingPlugin: DebugDrawerPlugin {
    public let title = "Send a test crash report"
    public let icon = "ladybug"

    /// The send and what it said, shared by every copy of the plugin the drawer keeps.
    let model: TestCrashReportModel

    /// The plugin, sending through the crash reporter `Container` resolves now.
    public init() {
        model = TestCrashReportModel()
    }

    public var body: some View {
        TestCrashReportView(model: model)
    }
}
