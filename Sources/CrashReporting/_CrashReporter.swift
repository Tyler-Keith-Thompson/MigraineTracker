#if canImport(Sentry)
    import DependencyInjection
    import Foundation
    import os

    // An actor: whether the SDK runs changes only as the one consent loop goes, and the drawer's test
    // error reads it; neither is hot, so the hops cost nothing. A Mutex couldn't be held across the
    // SDK's awaited start and close.
    /// Crash reporting, started and stopped as the person's choice changes.
    actor _CrashReporter: CrashReporter {
        private static let logger = Logger(subsystem: "CrashReporting", category: "CrashReporter")
        @ConstructorInjected(Container.crashReportingSDK) private var sdk: CrashReportingSDK
        /// Whether the SDK is running.
        private var isRunning = false

        func run(_ configuration: CrashReportingConfiguration, following consent: AsyncStream<Bool>) async {
            for await granted in consent {
                if granted {
                    await start(configuration)
                } else {
                    await stop(removing: configuration.cacheDirectory)
                }
            }
        }

        func sendTestError(_ description: String) async throws(CrashReportingStopped) {
            guard isRunning else { throw CrashReportingStopped() }
            await sdk.captureError(description)
        }

        /// Starts the SDK unless it is running.
        private func start(_ configuration: CrashReportingConfiguration) async {
            guard !isRunning else { return }
            isRunning = true
            await sdk.start(configuration)
            Self.logger.info("Crash reporting started")
        }

        // The directory goes even when the SDK never ran this launch: an earlier launch may have
        // been stopped before it could delete what the person had since opted out of.
        /// Closes the SDK if it is running, then deletes everything it keeps in `cacheDirectory`.
        private func stop(removing cacheDirectory: URL) async {
            if isRunning {
                isRunning = false
                await sdk.close()
                Self.logger.info("Crash reporting stopped")
            }
            do {
                try FileManager.default.removeItem(at: cacheDirectory)
            } catch CocoaError.fileNoSuchFile {
                // Nothing kept: nothing to delete.
            } catch {
                Self.logger.error("Crash reports kept on the device couldn't be deleted: \(String(describing: error), privacy: .public)")
            }
        }
    }
#endif
