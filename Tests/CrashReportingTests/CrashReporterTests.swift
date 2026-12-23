#if canImport(Sentry)
    @testable import CrashReporting
    import DependencyInjection
    import Foundation
    import Mockable
    import Testing

    // The real reporter over a mocked SDK, so no test installs a crash handler in the test runner.
    // Each test's cache directory is its own, in the process's temporary directory, and the consent
    // stream is written whole before the reporter reads it, so run(_:following:) returns once it has
    // followed every value.
    @Suite("CrashReporting: the reporter", .timeLimit(.minutes(1)))
    struct CrashReporterTests {
        @Test func theSDKIsNeverStartedWhileThePersonHasntOptedIn() async throws {
            let cacheDirectory = URL.temporaryDirectory.appending(path: "CrashReporterTests.notStarted.\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cacheDirectory) }
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@example.invalid/1",
                release: "app@1.0+1",
                environment: .debug,
                cacheDirectory: cacheDirectory
            )
            let (consent, writer) = AsyncStream.makeStream(of: Bool.self)
            writer.yield(false)
            writer.finish()
            await withTestContainer {
                let sdk = MockCrashReportingSDK()
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()

                await sut.run(configuration, following: consent)

                verify(sdk).start(.any).called(.never)
                verify(sdk).close().called(.never)
            }
        }

        @Test func optingInStartsTheSDKOnceWithTheConfiguration() async throws {
            let cacheDirectory = URL.temporaryDirectory.appending(path: "CrashReporterTests.started.\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cacheDirectory) }
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@example.invalid/1",
                release: "app@1.0+1",
                environment: .release,
                cacheDirectory: cacheDirectory
            )
            let (consent, writer) = AsyncStream.makeStream(of: Bool.self)
            writer.yield(true)
            writer.yield(true)
            writer.finish()
            await withTestContainer {
                let sdk = MockCrashReportingSDK()
                given(sdk).start(.any).willReturn()
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()

                await sut.run(configuration, following: consent)

                verify(sdk).start(.value(configuration)).called(.once)
                verify(sdk).close().called(.never)
            }
        }

        @Test func optingOutClosesTheSDKThenRemovesItsCacheDirectory() async throws {
            let cacheDirectory = URL.temporaryDirectory.appending(path: "CrashReporterTests.optOut.\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cacheDirectory) }
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@example.invalid/1",
                release: "app@1.0+1",
                environment: .debug,
                cacheDirectory: cacheDirectory
            )
            let report = cacheDirectory.appending(path: "io.sentry/envelopes/report")
            let (consent, writer) = AsyncStream.makeStream(of: Bool.self)
            writer.yield(true)
            writer.yield(false)
            writer.finish()
            await withTestContainer {
                let sdk = MockCrashReportingSDK()
                // The SDK writes a report while it runs; the directory still holds it as it closes.
                given(sdk).start(.any).willProduce { _ in
                    try? FileManager.default.createDirectory(at: report.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? Data("crash".utf8).write(to: report)
                }
                given(sdk).close().willProduce {
                    #expect(FileManager.default.fileExists(atPath: report.path(percentEncoded: false)))
                }
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()
                func sendAfterOptingOut() async throws(CrashReportingStopped) {
                    try await sut.sendTestError("after")
                }

                await sut.run(configuration, following: consent)

                let actualCacheExists = FileManager.default.fileExists(atPath: cacheDirectory.path(percentEncoded: false))
                verify(sdk).start(.any).called(.once)
                verify(sdk).close().called(.once)
                #expect(actualCacheExists == false)
                await #expect(throws: CrashReportingStopped.self) { try await sendAfterOptingOut() }
            }
        }

        @Test func aCacheLeftByAnEarlierLaunchIsRemovedWhenThePersonHasntOptedInWithoutClosing() async throws {
            let cacheDirectory = URL.temporaryDirectory.appending(path: "CrashReporterTests.leftOver.\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cacheDirectory) }
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@example.invalid/1",
                release: "app@1.0+1",
                environment: .debug,
                cacheDirectory: cacheDirectory
            )
            try FileManager.default.createDirectory(at: cacheDirectory.appending(path: "SentryCrash"), withIntermediateDirectories: true)
            try Data("crash".utf8).write(to: cacheDirectory.appending(path: "SentryCrash/report.json"))
            let (consent, writer) = AsyncStream.makeStream(of: Bool.self)
            writer.yield(false)
            writer.finish()
            await withTestContainer {
                let sdk = MockCrashReportingSDK()
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()

                await sut.run(configuration, following: consent)

                let actualCacheExists = FileManager.default.fileExists(atPath: cacheDirectory.path(percentEncoded: false))
                #expect(actualCacheExists == false)
                verify(sdk).start(.any).called(.never)
                verify(sdk).close().called(.never)
            }
        }

        @Test func optingInAgainStartsTheSDKAgain() async throws {
            let cacheDirectory = URL.temporaryDirectory.appending(path: "CrashReporterTests.again.\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cacheDirectory) }
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@example.invalid/1",
                release: "app@1.0+1",
                environment: .debug,
                cacheDirectory: cacheDirectory
            )
            let (consent, writer) = AsyncStream.makeStream(of: Bool.self)
            writer.yield(true)
            writer.yield(false)
            writer.yield(false)
            writer.yield(true)
            writer.finish()
            await withTestContainer {
                let sdk = MockCrashReportingSDK()
                given(sdk).start(.any).willReturn()
                given(sdk).close().willReturn()
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()

                await sut.run(configuration, following: consent)

                verify(sdk).start(.any).called(.exactly(2))
                verify(sdk).close().called(.once)
            }
        }

        @Test func aTestErrorBeforeThePersonOptsInThrowsCrashReportingStoppedAndSendsNothing() async throws {
            await withTestContainer {
                let sdk = MockCrashReportingSDK()
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()
                func sendBeforeOptingIn() async throws(CrashReportingStopped) {
                    try await sut.sendTestError("Sentry test error")
                }

                await #expect(throws: CrashReportingStopped.self) { try await sendBeforeOptingIn() }

                verify(sdk).captureError(.any).called(.never)
            }
        }

        @Test func aTestErrorWhileRunningGoesToTheSDKWithItsDescription() async throws {
            let cacheDirectory = URL.temporaryDirectory.appending(path: "CrashReporterTests.testError.\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cacheDirectory) }
            let configuration = CrashReportingConfiguration(
                dsn: "https://key@example.invalid/1",
                release: "app@1.0+1",
                environment: .debug,
                cacheDirectory: cacheDirectory
            )
            let (consent, writer) = AsyncStream.makeStream(of: Bool.self)
            writer.yield(true)
            writer.finish()
            let expected = "Sentry test error 2026-12-23T10:00:00Z"
            try await withTestContainer {
                let sdk = MockCrashReportingSDK()
                given(sdk).start(.any).willReturn()
                given(sdk).captureError(.any).willReturn()
                Container.crashReportingSDK.register { sdk }
                Container.crashReporter.useProduction()
                let sut = Container.crashReporter()
                await sut.run(configuration, following: consent)

                try await sut.sendTestError(expected)

                verify(sdk).captureError(.value(expected)).called(.once)
            }
        }

        @Test func theReleaseIsTheBundleIdentifierVersionAndBuildInSentrysForm() {
            let expected = "io.github.example.app@1.2+34"

            let actual = CrashReportingConfiguration.release(bundleIdentifier: "io.github.example.app", version: "1.2", build: "34")

            #expect(actual == expected)
        }

        @Test func theDefaultCacheDirectoryIsADirectoryOfItsOwnInCaches() {
            let expected = URL.cachesDirectory.appending(path: "CrashReporting", directoryHint: .isDirectory)

            let actual = CrashReportingConfiguration(dsn: "https://key@example.invalid/1", release: "app@1.0+1", environment: .debug).cacheDirectory

            #expect(actual == expected)
        }
    }
#endif
