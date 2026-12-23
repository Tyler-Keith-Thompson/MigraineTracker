#if canImport(Sentry)
    import Foundation
    import Sentry

    extension Options {
        /// The SDK's options for `configuration`: crash reports alone, each cut down by
        /// ``EventScrubber`` before it leaves, and nothing else the SDK can collect.
        ///
        /// - Parameter configuration: Where reports go and the build they name.
        convenience init(crashReporting configuration: CrashReportingConfiguration) {
            self.init()
            dsn = configuration.dsn
            releaseName = configuration.release
            environment = configuration.environment.rawValue
            cacheDirectoryPath = configuration.cacheDirectory.path(percentEncoded: false)
            debug = false

            // Nothing that names or follows the person: no IP address, user or request bodies, no
            // session of release health (its envelope carries the install's identifier), no scope
            // written to the disk for the next launch.
            sendDefaultPii = false
            enableAutoSessionTracking = false
            enableScopePersistence = false

            // Nothing of the screen: no screenshot, no view hierarchy, no replay. The SDK has these
            // only where UIKit draws the screen.
            #if os(iOS) || os(tvOS) || os(visionOS)
                attachScreenshot = false
                attachViewHierarchy = false
                sessionReplay.sessionSampleRate = 0
                sessionReplay.onErrorSampleRate = 0
            #endif

            // No breadcrumb, network ones included: Open-Meteo's URLs carry the person's coordinates.
            // And no swizzling at all, which every automatic breadcrumb and trace hooks in through.
            maxBreadcrumbs = 0
            enableAutoBreadcrumbTracking = false
            enableNetworkBreadcrumbs = false
            beforeBreadcrumb = { _ in nil }
            enableSwizzling = false
            enableDataSwizzling = false
            enableCaptureFailedRequests = false

            // No tracing, no profiling, no logs, no metrics.
            tracesSampleRate = nil
            enableAutoPerformanceTracing = false
            enableNetworkTracking = false
            enableFileIOTracing = false
            enableCoreDataTracing = false
            #if os(iOS) || os(tvOS) || os(visionOS)
                enableUIViewControllerTracing = false
                enableUserInteractionTracing = false
                enablePreWarmedAppStartTracing = false
            #endif
            #if os(iOS) || os(macOS)
                configureProfiling = nil
                enableMetricKit = false
            #endif
            enableLogs = false
            enableMetrics = false
            sendClientReports = false

            beforeSend = { EventScrubber.scrub($0) }
        }
    }
#endif
