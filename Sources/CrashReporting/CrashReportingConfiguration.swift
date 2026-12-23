#if canImport(Sentry)
    public import Foundation

    /// Where crash reports go and what each says of the build that sent it.
    public struct CrashReportingConfiguration: Sendable, Hashable {
        /// The Sentry project's DSN, its public client key: it sends reports to the project and reads
        /// nothing.
        public var dsn: String
        /// The build that sends each report, in Sentry's form: `<bundle identifier>@<version>+<build>`.
        public var release: String
        /// Whether the build that sends each report is a debug or a release build.
        public var environment: CrashReportingEnvironment
        /// The directory the SDK keeps everything in on the device: the reports not yet sent, the crash
        /// handler's files and its install's identifier. Removed whole when the person opts out.
        public var cacheDirectory: URL

        /// A configuration sending to `dsn`, each report naming `release` and `environment`, the SDK's
        /// files kept in `cacheDirectory`.
        ///
        /// - Parameters:
        ///   - dsn: The Sentry project's DSN.
        ///   - release: The build, as ``release(bundleIdentifier:version:build:)`` writes it.
        ///   - environment: Whether this is a debug or a release build.
        ///   - cacheDirectory: The SDK's own directory; ``defaultCacheDirectory`` unless given.
        public init(
            dsn: String,
            release: String,
            environment: CrashReportingEnvironment,
            cacheDirectory: URL = Self.defaultCacheDirectory
        ) {
            self.dsn = dsn
            self.release = release
            self.environment = environment
            self.cacheDirectory = cacheDirectory
        }

        // A directory of its own rather than Caches itself, the SDK's default: the SDK writes there
        // beside other code's files, and opting out removes this directory whole.
        /// `CrashReporting` in the app's Caches directory.
        public static var defaultCacheDirectory: URL {
            URL.cachesDirectory.appending(path: "CrashReporting", directoryHint: .isDirectory)
        }

        /// A release in Sentry's form, the one its own default takes from the bundle.
        ///
        /// - Parameters:
        ///   - bundleIdentifier: The app's bundle identifier.
        ///   - version: Its marketing version, `CFBundleShortVersionString`.
        ///   - build: Its build number, `CFBundleVersion`.
        /// - Returns: `<bundleIdentifier>@<version>+<build>`.
        public static func release(bundleIdentifier: String, version: String, build: String) -> String {
            "\(bundleIdentifier)@\(version)+\(build)"
        }
    }

    /// Whether a report comes from a debug or a release build, as Sentry's environment.
    public enum CrashReportingEnvironment: String, Sendable, Hashable, CaseIterable {
        /// A debug build: the simulator's, or one installed on a device to try.
        case debug
        /// An optimized build.
        case release
    }
#endif
