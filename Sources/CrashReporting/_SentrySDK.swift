#if canImport(Sentry)
    import Foundation
    import Sentry

    /// The SDK's static calls, as ``CrashReportingSDK``.
    struct _SentrySDK: CrashReportingSDK {
        // On the main actor, as Sentry asks: its start installs handlers some of which touch UIKit.
        @MainActor
        func start(_ configuration: CrashReportingConfiguration) {
            SentrySDK.start(options: Options(crashReporting: configuration))
        }

        // Off the main actor: close flushes for up to its shutdown time and hops to the main queue
        // itself for what needs it, so holding the main actor would stall the screen meanwhile.
        func close() async {
            SentrySDK.close()
        }

        func captureError(_ description: String) async {
            // The debug description is what Sentry reads into the exception's value; the domain names
            // where it came from, the code nothing.
            let error = NSError(
                domain: "CrashReporting",
                code: 0,
                userInfo: [NSDebugDescriptionErrorKey: description]
            )
            SentrySDK.capture(error: error)
        }
    }
#endif
