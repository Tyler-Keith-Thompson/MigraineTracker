#if canImport(Sentry)
    @testable import CrashReporting
    import Foundation
    import Sentry
    import Testing

    // The options the SDK is started with, made from a configuration without starting anything.
    // The Mac runs the options every platform has, the simulator (CrashReportingTestsSimulator) the
    // screen's too.
    @Suite("CrashReporting: the SDK's options")
    struct OptionsTests {
        @Test func theOptionsCarryTheDSNReleaseEnvironmentAndCacheDirectory() {
            let cacheDirectory = URL(filePath: "/tmp/CrashReporting", directoryHint: .isDirectory)
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@o1.ingest.us.sentry.io/2",
                release: "io.github.example.app@1.2+34",
                environment: .release,
                cacheDirectory: cacheDirectory
            )

            let sut = Options(crashReporting: configuration)

            #expect(sut.dsn == "https://key@o1.ingest.us.sentry.io/2")
            #expect(sut.releaseName == "io.github.example.app@1.2+34")
            #expect(sut.environment == "release")
            #expect(sut.cacheDirectoryPath == "/tmp/CrashReporting/")
        }

        @Test func aDebugBuildsEnvironmentIsDebug() {
            let configuration = CrashReportingConfiguration(dsn: "https://key@o1.ingest.us.sentry.io/2", release: "app@1+1", environment: .debug)

            let sut = Options(crashReporting: configuration)

            #expect(sut.environment == "debug")
        }

        @Test func nothingThatNamesOrFollowsThePersonIsCollected() {
            let configuration = CrashReportingConfiguration(dsn: "https://key@o1.ingest.us.sentry.io/2", release: "app@1+1", environment: .debug)

            let sut = Options(crashReporting: configuration)

            #expect(sut.sendDefaultPii == false)
            #expect(sut.enableAutoSessionTracking == false)
            #expect(sut.enableScopePersistence == false)
            #expect(sut.debug == false)
        }

        @Test func noBreadcrumbIsKeptNetworkOnesIncluded() throws {
            let configuration = CrashReportingConfiguration(dsn: "https://key@o1.ingest.us.sentry.io/2", release: "app@1+1", environment: .debug)
            let breadcrumb = Breadcrumb(level: .info, category: "http")
            breadcrumb.setData(value: "https://api.open-meteo.com/v1/forecast?latitude=40.71&longitude=-74.01", key: "url")

            let sut = Options(crashReporting: configuration)

            let beforeBreadcrumb = try #require(sut.beforeBreadcrumb)
            let actual = beforeBreadcrumb(breadcrumb)
            #expect(sut.maxBreadcrumbs == 0)
            #expect(sut.enableAutoBreadcrumbTracking == false)
            #expect(sut.enableNetworkBreadcrumbs == false)
            #expect(actual == nil)
            #expect(sut.enableSwizzling == false)
            #expect(sut.enableDataSwizzling == false)
            #expect(sut.enableCaptureFailedRequests == false)
        }

        @Test func tracingProfilingLogsAndMetricsAreOff() {
            let configuration = CrashReportingConfiguration(dsn: "https://key@o1.ingest.us.sentry.io/2", release: "app@1+1", environment: .debug)

            let sut = Options(crashReporting: configuration)

            #expect(sut.tracesSampleRate == nil)
            #expect(sut.isTracingEnabled == false)
            #expect(sut.enableAutoPerformanceTracing == false)
            #expect(sut.enableNetworkTracking == false)
            #expect(sut.enableFileIOTracing == false)
            #expect(sut.enableCoreDataTracing == false)
            #if os(iOS) || os(macOS)
                #expect(sut.configureProfiling == nil)
                #expect(sut.enableMetricKit == false)
            #endif
            #expect(sut.enableLogs == false)
            #expect(sut.enableMetrics == false)
            #expect(sut.sendClientReports == false)
        }

        #if os(iOS)
            @Test func noScreenshotViewHierarchyReplayOrScreenTracingIsTaken() {
                let configuration = CrashReportingConfiguration(dsn: "https://key@o1.ingest.us.sentry.io/2", release: "app@1+1", environment: .debug)

                let sut = Options(crashReporting: configuration)

                #expect(sut.attachScreenshot == false)
                #expect(sut.attachViewHierarchy == false)
                #expect(sut.sessionReplay.sessionSampleRate == 0)
                #expect(sut.sessionReplay.onErrorSampleRate == 0)
                #expect(sut.enableUIViewControllerTracing == false)
                #expect(sut.enableUserInteractionTracing == false)
                #expect(sut.enablePreWarmedAppStartTracing == false)
            }
        #endif

        @Test func beforeSendScrubsEachEvent() throws {
            let configuration = CrashReportingConfiguration(dsn: "https://key@o1.ingest.us.sentry.io/2", release: "app@1+1", environment: .debug)
            let event = Event(level: .fatal)
            event.user = User(userId: "person")
            event.extra = ["latitude": 40.71]

            let sut = Options(crashReporting: configuration)

            let beforeSend = try #require(sut.beforeSend)
            let actual = try #require(beforeSend(event))
            #expect(actual.user == nil)
            #expect(actual.extra == nil)
        }
    }
#endif
