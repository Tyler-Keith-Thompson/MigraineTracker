# Planted bugs for CrashReporting; run with `just mutate CrashReporting`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/CrashReporting/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): scopepersisted. Sentry 9.38 already leaves
# enableScopePersistence off; the option is set anyway so a later default can't turn it on, and
# OptionsTests pins that it is off.
#
# Not planted: _SentrySDK.swift, the conformer over Sentry's static calls. A test that ran it would
# install Sentry's crash handler in the test runner and send to the network; the seam is there so
# none does. Its one choice, the test error's words in NSDebugDescriptionErrorKey, shows in Sentry.
#
# Not planted: the cache directory's removal failing with anything but a missing file, which only
# logs. A test can't make FileManager refuse a directory it made without changing permissions under
# Bazel's sandbox, and the log is the whole of what it does.
#
# Not planted: the options' `#if os(iOS)` settings on the Mac, where they don't compile. The
# simulator bundle (CrashReportingTestsSimulator) runs under each mutant too and catches those.
#
# CrashReporting.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["CrashReportingTests"]

R = "_CrashReporter.swift"
E = "EventScrubber.swift"
O = "Options+CrashReporting.swift"
C = "CrashReportingConfiguration.swift"

MUTANTS = [
    # Consent: started only on a yes, once, and stopped on a no.
    Mutant("startsregardless", R, "granted", "true", nth=1),
    Mutant("neverstarts", R, "await start(configuration)", "", mode="stmt"),
    Mutant("startstwice", R, "guard !isRunning else { return }", "", mode="stmt"),
    Mutant("notmarkedrunning", R, "isRunning = true", "", mode="stmt"),
    Mutant("neverstops", R, "await stop(removing: configuration.cacheDirectory)", "", mode="stmt"),
    Mutant("neverclosed", R, "await sdk.close()", "", mode="stmt"),
    Mutant("staysrunning", R, "isRunning = false", "", mode="stmt", nth=1),
    Mutant("closedwhennotrunning", R, "isRunning", "true", nth=4),
    Mutant("cachekept", R, "try FileManager.default.removeItem(at: cacheDirectory)", "", mode="stmt"),
    Mutant("testerroralwayssent", R, "guard isRunning else { throw CrashReportingStopped() }", "", mode="stmt"),
    Mutant("testerrordropped", R, "await sdk.captureError(description)", "", mode="stmt"),
    # The scrub: each field cleared.
    Mutant("messagekept", E, "event.message = nil", "", mode="stmt"),
    Mutant("errorkept", E, "event.error = nil", "", mode="stmt"),
    Mutant("requestkept", E, "event.request = nil", "", mode="stmt"),
    Mutant("userkept", E, "event.user = nil", "", mode="stmt"),
    Mutant("breadcrumbskept", E, "event.breadcrumbs = nil", "", mode="stmt"),
    Mutant("extrakept", E, "event.extra = nil", "", mode="stmt"),
    Mutant("tagskept", E, "event.tags = nil", "", mode="stmt"),
    Mutant("moduleskept", E, "event.modules = nil", "", mode="stmt"),
    Mutant("fingerprintkept", E, "event.fingerprint = nil", "", mode="stmt"),
    Mutant("transactionkept", E, "event.transaction = nil", "", mode="stmt"),
    Mutant("loggerkept", E, "event.logger = nil", "", mode="stmt"),
    Mutant("servernamekept", E, "event.serverName = nil", "", mode="stmt"),
    Mutant("contextskept", E, "event.context = event.context?.keeping(keptContexts)", "", mode="stmt"),
    Mutant("contextsdropped", E, "event.context = event.context?.keeping(keptContexts)", "event.context = nil", mode="stmt"),
    Mutant("everycontextkept", E, "kept[context.key]", "Optional(kept[context.key] ?? Set(context.value.keys))"),
    Mutant("everykeykept", E, "keys.contains($0.key)", "true"),
    Mutant("emptycontextkept", E, "!values.isEmpty", "true"),
    Mutant("nocontextsasempty", E, "scrubbed.isEmpty ? nil : scrubbed", "scrubbed"),
    Mutant("exceptionsunscrubbed", E, "event.exceptions?.forEach { $0.scrub() }", "", mode="stmt"),
    Mutant("threadsunscrubbed", E, "event.threads?.forEach { $0.stacktrace?.scrub() }", "", mode="stmt"),
    Mutant("stackunscrubbed", E, "event.stacktrace?.scrub()", "", mode="stmt", nth=0),
    Mutant("mechanismdatakept", E, "mechanism?.data = nil", "", mode="stmt"),
    Mutant("mechanismdesckept", E, "mechanism?.desc = nil", "", mode="stmt"),
    Mutant("mechanismlinkkept", E, "mechanism?.helpLink = nil", "", mode="stmt"),
    Mutant("exceptionstackunscrubbed", E, "stacktrace?.scrub()", "", mode="stmt", nth=2),
    Mutant("framevarskept", E, "frame.vars = nil", "", mode="stmt"),
    Mutant("contextlinekept", E, "frame.contextLine = nil", "", mode="stmt"),
    Mutant("precontextkept", E, "frame.preContext = nil", "", mode="stmt"),
    Mutant("postcontextkept", E, "frame.postContext = nil", "", mode="stmt"),
    Mutant("devicemodelkept", E, "[\"family\"]", "Set([\"family\", \"model\"])"),
    # The options.
    Mutant("nodsn", O, "dsn = configuration.dsn", "", mode="stmt"),
    Mutant("norelease", O, "releaseName = configuration.release", "", mode="stmt"),
    Mutant("noenvironment", O, "environment = configuration.environment.rawValue", "", mode="stmt"),
    Mutant("defaultcache", O, "cacheDirectoryPath = configuration.cacheDirectory.path(percentEncoded: false)", "", mode="stmt"),
    Mutant("pii", O, "sendDefaultPii = false", "sendDefaultPii = true", mode="stmt"),
    Mutant("sessions", O, "enableAutoSessionTracking = false", "", mode="stmt"),
    Mutant("scopepersisted", O, "enableScopePersistence = false", "", mode="stmt"),
    Mutant("screenshots", O, "attachScreenshot = false", "attachScreenshot = true", mode="stmt"),
    Mutant("viewhierarchy", O, "attachViewHierarchy = false", "attachViewHierarchy = true", mode="stmt"),
    Mutant("replay", O, "sessionReplay.sessionSampleRate = 0", "sessionReplay.sessionSampleRate = 1", mode="stmt"),
    Mutant("replayonerror", O, "sessionReplay.onErrorSampleRate = 0", "sessionReplay.onErrorSampleRate = 1", mode="stmt"),
    Mutant("breadcrumbsmax", O, "maxBreadcrumbs = 0", "", mode="stmt"),
    Mutant("autobreadcrumbs", O, "enableAutoBreadcrumbTracking = false", "", mode="stmt"),
    Mutant("networkbreadcrumbs", O, "enableNetworkBreadcrumbs = false", "", mode="stmt"),
    Mutant("beforebreadcrumb", O, "beforeBreadcrumb = { _ in nil }", "", mode="stmt"),
    Mutant("swizzling", O, "enableSwizzling = false", "", mode="stmt"),
    Mutant("failedrequests", O, "enableCaptureFailedRequests = false", "", mode="stmt"),
    Mutant("tracing", O, "tracesSampleRate = nil", "tracesSampleRate = 1", mode="stmt"),
    Mutant("autoperformance", O, "enableAutoPerformanceTracing = false", "", mode="stmt"),
    Mutant("networktracking", O, "enableNetworkTracking = false", "", mode="stmt"),
    Mutant("viewcontrollertracing", O, "enableUIViewControllerTracing = false", "", mode="stmt"),
    Mutant("metrickit", O, "enableMetricKit = false", "enableMetricKit = true", mode="stmt"),
    Mutant("clientreports", O, "sendClientReports = false", "", mode="stmt"),
    Mutant("unscrubbed", O, "beforeSend = { EventScrubber.scrub($0) }", "", mode="stmt"),
    # The release's form and the default cache.
    Mutant("releasewithoutbuild", C, "\"\\(bundleIdentifier)@\\(version)+\\(build)\"", "\"\\(bundleIdentifier)@\\(version)\""),
    Mutant("cacheinsentrysdefault", C, "\"CrashReporting\"", "\"io.sentry\""),
]
