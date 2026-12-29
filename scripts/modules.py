#!/usr/bin/env python3
"""The module graph, written once.

swift/Package.swift (the packages Bazel resolves), every Sources/*/BUILD.bazel and Tests/*/BUILD.bazel, the
umbrella module, tools/performance_tests.bzl, tools/executables.bzl, tools/examples.bzl,
tools/ios.bzl (the iOS modules and simulator tests),
tools/live_tests.bzl, tools/macros.bzl and tools/swift_version.bzl are generated from the tables
below. Run `just modules` after editing them.

Modules are named after the concept they hold, with a `Module` suffix only where the module
would otherwise share a name with its main type (`GreetingModule` would hold `Greeting`). No
catch-all modules ("Core", "Utilities").
"""

import ast
import collections
import glob
import os
import re
import sys

# The package, umbrella module and test-support module take the project's name. A package whose
# main module takes the project's name (`import MigraineTracker` is that module, not an umbrella) lists
# it in MODULES like any other, and then has no umbrella.
PROJECT = "MigraineTracker"
TEST_SUPPORT = f"{PROJECT}TestSupport"

# External packages: (identity, url, minimum version). A dependency written "identity/Product"
# in the tables below refers to a product of one of these. A version written "exact:1.2.3" pins
# that release, for a package whose later releases resolve differently on different toolchains
# (Bazel resolves on each machine with its own swift). One written "minor:0.1.3" takes patch
# releases only, for a 0.x package whose minor releases break its API; check() refuses a bare 0.x
# version, which would take them. One written
# "range:603.0.0..<605.0.0" admits every release from the first version up to, not including, the
# second, for a package whose next major releases still work (swift-syntax for a macro, beside a
# package capped below its newest major). After adding one:
# `just modules`, add `swiftpkg_<identity>` (hyphens as underscores) to use_repo in MODULE.bazel,
# `just resolve`.
PACKAGES = [
    # Tests only: property checks with shrinking, for Swift Testing.
    ("swift-property-based", "https://github.com/x-sheep/swift-property-based", "2.0.1"),
    # Seeded generators and draws that reproduce on every platform: the tests' randomized inputs, and
    # SampleData's synthetic week.
    ("swiftprng", "https://github.com/Tyler-Keith-Thompson/SwiftPRNG", "minor:0.0.15"),
    # Mocks generated from protocols (`@Mockable`). Uncomment when a module first needs one; see
    # MOCKING below.
    # ("mockable", "https://github.com/Kolos65/Mockable", "minor:0.6.4"),
    # Seams: protocols resolved through `Container`, with `withTestContainer` for tests.
    ("dependencyinjection", "https://github.com/Tyler-Keith-Thompson/DependencyInjection", "1.0.36"),
    # Async work as composable units (`DeferredTask`) and Combine-style operators.
    ("afluent", "https://github.com/Tyler-Keith-Thompson/Afluent", "1.1.70"),
    ("mockable", "https://github.com/Kolos65/Mockable", "minor:0.6.4"),
    # `merge`: the fills and the unit picks the watch's report is sent again after, as one sequence.
    ("swift-async-algorithms", "https://github.com/apple/swift-async-algorithms", "1.1.7"),
    # Clocks a test advances by hand (`TestClock`); pinned, as later releases resolve differently.
    # 1.1.1 at least: RESTService's SSEService requires it.
    ("swift-clocks", "https://github.com/pointfreeco/swift-clocks", "exact:1.1.1"),
    # The simulator tests only: main-actor work on one serial executor.
    ("swift-concurrency-extras", "https://github.com/pointfreeco/swift-concurrency-extras", "1.4.3"),
    # The debug drawer the app opens in debug builds; release builds get its no-op stand-ins.
    # Patch releases only: its 0.x minor releases change the install API.
    ("debugdrawer", "https://github.com/Tyler-Keith-Thompson/DebugDrawer", "minor:0.1.3"),
    # View tests only: view inspection, snapshots, and the issue reporting snapshot failures go
    # through (IssueReportingTestSupport routes it to Swift Testing).
    ("viewinspector", "https://github.com/nalexn/ViewInspector", "minor:0.10.5"),
    ("swift-snapshot-testing", "https://github.com/pointfreeco/swift-snapshot-testing", "1.19.7"),
    ("swift-custom-dump", "https://github.com/pointfreeco/swift-custom-dump", "exact:1.7.0"),
    ("xctest-dynamic-overlay", "https://github.com/pointfreeco/xctest-dynamic-overlay", "1.9.0"),
    # The weather source's HTTP client: requests as lazy units of work over a mocked transport, and
    # `#URL` literals. Patch releases only: its 0.0.x releases may change the API. 0.0.140, as
    ("restservice", "https://github.com/Tyler-Keith-Thompson/RESTService", "minor:0.0.141"),
    # Tests only: the logger RESTService's client writes to, silenced in tests.
    ("swift-log", "https://github.com/apple/swift-log", "1.17.2"),
    # Typed usage analytics: the tracker, the person's consent, the records kept on disk until
    # delivered, and the screens' tracking. Patch releases only: its 0.0.x releases may change the API.
    ("traffluent", "https://github.com/Tyler-Keith-Thompson/Traffluent", "minor:0.0.135"),
    # Tests only: FilePath, the directory the analytics tests' store on disk is opened in.
    ("swift-system", "https://github.com/apple/swift-system", "1.9.1"),
    # NoOpInstrument, which PostHog's destination sends no trace context through; Traffluent
    # resolves it already.
    ("swift-distributed-tracing", "https://github.com/apple/swift-distributed-tracing", "1.8.0"),
    # Remote logging: the app's own entries read back from the system's log on the device (OSLogStore),
    # polled and handed to a driver with their composed messages.
    ("oslogclient", "https://github.com/CheekyGhost-Labs/OSLogClient", "2.0.1"),
    # Crash reports, sent to Sentry only while the person shares how they use the app
    # (CrashReporting). Its `Sentry` product is the static xcframework Sentry publishes for each
    # release, which Bazel imports as it is.
    ("sentry-cocoa", "https://github.com/getsentry/sentry-cocoa", "9.38.0"),
    # The timers and counters of the app's own work (Telemetry), sent with its traces (TelemetryExport);
    # TestMetrics for the tests. 2.13 at least: withMetricsFactory, a factory a test binds to its task.
    ("swift-metrics", "https://github.com/apple/swift-metrics", "2.13.1"),
    # Typed feature flags read through one client, whatever vendor answers them; PostHogFlags is
    # the app's own PostHog vendor. Patch releases only: its 0.0.x releases may change the API.
    ("experimentationservice", "https://github.com/Tyler-Keith-Thompson/ExperimentationService", "minor:0.0.58"),
]

# The traits a package is built with, by identity from PACKAGES: {"<identity>": ["<Trait>", ...]}.
# swift/Package.swift gets `traits: [...]`, which replaces the package's default traits, so an empty
# list turns them all off. A package not listed keeps its defaults, and so does one whose list holds
# "default" (SwiftPM's own `.defaults`), beside the others named. {"swift-example": []}
PACKAGE_TRAITS = {}

# Packages that only Apple platforms build (Objective-C, or wrappers of Apple frameworks), by
# identity. Bazel links their products on Apple platforms only (a `select`), so the same targets
# still build elsewhere, where the code using them is left out by `#if canImport`.
APPLE_ONLY_PACKAGES = ["sentry-cocoa"]

# Test targets with nothing to run off Apple platforms (all their tests under `#if os(macOS)`), by
# name. Bazel runs them on macOS alone: elsewhere they are incompatible, so `bazel test //...` skips
# them, where a test binary that ran no tests would fail.
APPLE_ONLY_TESTS = ["CrashReportingTests", "CrashReportingDrawerTests"]

# Test targets that also run in the iOS simulator, by name: tests of a module every platform builds
# that holds code for UIKit alone (`#if canImport(UIKit)`), or whose tests reach the Keychain, which
# only tools/test_host is entitled to (`#if os(iOS)`). Each keeps its swift_test on the Mac
# (and Linux), and gains `<name>Simulator`, an ios_unit_test of the same
# test library hosted by tools/test_host, which Bazel runs on macOS alone. A target that depends on
# an iOS module or a Bazel label runs in the simulator alone already and isn't listed. Needs the
# test host and .bazelrc's simulator settings, which the app type, --ios and --simulator ship. A
# target in PERFORMANCE_TESTS too takes only its debug tests into the simulator; its Performance/
# tests stay on the Mac and Linux.
# Not listed, though their modules hold code under `#if os(iOS)`: BarometerServiceTests, whose
# Core Motion branch (`os(iOS) || os(watchOS)`) WATCH_SIMULATOR_TESTS runs it through already, and
# WatchTransferTests, whose WatchConnectivity branch no test reaches (a real WCSession needs a paired
# watch) and whose tests all run on the Mac and in the watch simulator as well.
SIMULATOR_TESTS = ["CrashReportingTests", "LocationServiceTests", "HistoryBackfillTests", "HealthServiceTests", "CalendarServiceTests", "KeySharingTests", "EnvelopeEncryptionTests", "SiriIntentsTests"]

# The files of a SIMULATOR_TESTS target its simulator bundle takes, by test target name: the tests
# of the code under `#if canImport(UIKit)` or `#if os(iOS)`, or of the Keychain, each file of
# `Tests/<name>/`. Every other test of the target runs on the Mac alone, where it covers the same
# code, so the simulator builds and runs only what it alone can. A target not listed takes all its
# files. Each file must compile without the target's others.
SIMULATOR_TEST_SOURCES = {
    # The options set only on iOS (screenshots, the view hierarchy, session replay, view tracing).
    "CrashReportingTests": ["OptionsTests.swift"],
    # The Core Location manager, undecided in the test host.
    "LocationServiceTests": ["LocationManagerTests.swift"],
    # BGTaskScheduler's refusal of a refresh in the simulator.
    "HistoryBackfillTests": ["BackgroundTaskSchedulerTests.swift"],
    # What the store builds for HealthKit and reads back.
    "HealthServiceTests": ["HealthKitTranslationTests.swift", "HealthKitFeatureTranslationTests.swift"],
    # EventKit's authorization statuses.
    "CalendarServiceTests": ["CalendarAccessTranslationTests.swift"],
    # DeviceKind's UIKit branch: the simulator names itself an iPhone.
    "KeySharingTests": ["KeySharingCloudKitTests.swift"],
    # The real Keychain, which only tools/test_host is entitled to.
    "EnvelopeEncryptionTests": ["KeychainTests.swift"],
    # UIApplication's word on whether the device is locked.
    "SiriIntentsTests": ["DeviceLockTests.swift"],
}

# Test targets that also run in the watchOS, tvOS or visionOS simulator, by name: tests of a library
# module that holds code for that platform alone (`#if os(watchOS)`, `os(tvOS)`, `os(visionOS)`),
# or of views. Each keeps its other runners, and gains
# `<name><Stem>Simulator`, a unit test of the same tests (hostless, unless HOSTED_SIMULATOR_TESTS
# lists it) that tools/<platform>'s runner runs in the simulator, and
# `<name><Stem>Device`, which builds and links that bundle for the platform's devices (watchOS's
# arm64_32 has a 32-bit `Int`). The stems are Watch, TV and Vision (apple_simulator_platforms). Bazel
# runs both on macOS alone. Its exit tests sit under `#if !os(iOS) && !os(watchOS) && !os(tvOS) &&
# !os(visionOS)`, as none of those has them. Needs tools/<platform> and tools/apple_simulator, which
# --watchos, --tvos and --visionos ship. A target in PERFORMANCE_TESTS too takes only its debug
# tests into the simulator.
WATCH_SIMULATOR_TESTS = ["BarometerServiceTests", "EnvelopeEncryptionTests", "LocalNotificationsModuleTests", "MigraineLogTests", "MigrainePredictionTests", "PressureHistoryTests", "PressureTrendTests", "PressureUnitsTests", "RiskQuestionModuleTests", "WatchMovementTests", "WatchTransferTests", "WatchHomeFeatureTests", "PressureWidgetFeatureTests", "IntentSupportTests", "WatchSiriIntentsTests"]
TVOS_SIMULATOR_TESTS = []
VISIONOS_SIMULATOR_TESTS = []
# Of the test targets in WATCH_SIMULATOR_TESTS, TVOS_SIMULATOR_TESTS and VISIONOS_SIMULATOR_TESTS,
# those whose tests run inside a host app (tools/<platform>:test_host) rather than hostless: tests of
# code that needs a running application or a scene (UIApplication.shared, connectedScenes, a window),
# or, on watchOS, views ViewInspector hosts (`ViewHosting.host`), which it shows through the host
# app's root view. A hosted run goes through xcodebuild and is slower, so list only what needs it.
# The device build of a hosted target links a hostless copy of the bundle
# (`<name><Stem>DeviceBundle`), as a hosted bundle can't be built for a device without a
# provisioning profile.
HOSTED_SIMULATOR_TESTS = ["WatchHomeFeatureTests"]

# Deployment targets above WATCHOS_MINIMUM, TVOS_MINIMUM or VISIONOS_MINIMUM for one test target's
# watchOS, tvOS or visionOS tests, by test target name and platform ("watchos", "tvos", "visionos"):
# for tests of a package that builds only at a later version. Its unit test and device build take the
# version, and so do the first-party modules they build; a package keeps the minimum it declares,
# and rules_swift_package_manager refuses a target below it that imports it.
SIMULATOR_TEST_MINIMUMS = {}

# Environment variables a test target's tests read, by test target name: Bazel runs a test with
# almost none of the caller's environment, so each name listed is handed through to that target's
# runners alone (`env_inherit` on its swift_test, its Performance/ one and its simulator
# ios_unit_test), and only those targets' cached results depend on the variable's value. For an
# integration test that runs only when a variable is set, such as one naming a database the
# developer starts. `--test_env` in .bazelrc would hand it to every test instead.
# {"GreetingsTests": ["TEST_DATABASE_URL"]}
TEST_ENVIRONMENT = {}

# Test targets that reach a real service over the network, by name: opt-in checks against a live API
# that read a credential from TEST_ENVIRONMENT and skip themselves without it. Their swift_test
# carries LIVE_TEST_TAGS,
# so `bazel test //...` and `just test` never run them: name the target (`just live-test`). Their
# library still builds under `bazel build //...`, so a change that breaks their code fails there.
# Each needs a test that runs without the credential, as rules_swift's runner fails a target whose
# tests were all skipped.
# ["GreetingsLiveTests"]
LIVE_TESTS = ["WeatherHistoryLiveTests", "AirQualityHistoryLiveTests"]

# A live test's swift_test tags: `manual` leaves it out of `//...`; `requires-network` lets the
# sandbox reach the network; `external` keeps its result out of every cache, since it depends on a
# service and not on its inputs; `no-remote` keeps the action, whose environment holds the
# credential, off the remote cache and executor; `no-cache` keeps it out of the local --disk_cache
# too, which other checkouts share.
LIVE_TEST_TAGS = ["manual", "requires-network", "external", "no-remote", "no-cache"]

# Swift language features a target compiles with, by name from MODULES or TEST_TARGETS (a test
# target's speed-reliant target, PERFORMANCE_TESTS, takes its features too). EXPERIMENTAL_FEATURES
# are the compiler's `-enable-experimental-feature` names, UPCOMING_FEATURES its
# `-enable-upcoming-feature` ones (a future language mode's, early), which the swift_library gets
# in its `copts`. Only the target named
# compiles with the feature: a module that uses it in its implementation alone needs nothing in
# its dependents. A release compiler refuses an experimental feature not marked as available in
# production, so build with Xcode's toolchain, not only a development snapshot, after adding one.
# {"Greetings": ["Extern"]}, {"GreetingsTests": ["ExistentialAny"]}
EXPERIMENTAL_FEATURES = {}
UPCOMING_FEATURES = {}

# Apple frameworks a module names to the linker, by name from MODULES: the compiler links every
# framework a source imports on its own, but rules_apple reads a library's App Intents only when its
# link flags name AppIntents (each app's `app_intents`, Apps/MigraineTracker/BUILD.bazel and
# Apps/MigraineTrackerWatch/BUILD.bazel).
SDK_FRAMEWORKS = {"SiriIntents": ["AppIntents"], "WatchSiriIntents": ["AppIntents"]}

# The product whose macro generates mocks. A module that depends on it is compiled with the
# MOCKING condition in debug builds only (--compilation_mode=dbg), so `@Mockable` emits Mock<Protocol> types for tests and release
# builds carry none.
MOCKING = "mockable/Mockable"

# (name, group, description, dependencies)
MODULES = [
    # Example
    ("BarometerService", "App", "Barometric pressure where the person is, read from the iPhone's barometer behind a mocked seam, and the motion access it needs, asked for by starting it; the pressure reading every source gives, with the rest of the hour's weather and its air quality from the weather source, and the weather source's forecast for an hour still to come.", ["afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("PressureUnits", "App", "The unit pressure is shown in, inches of mercury unless the person picks hectopascals, told to whatever listens each time the person picks one, and the one way every screen converts, rounds and writes a pressure; and the unit temperature is shown in, the region's (Fahrenheit or Celsius) until the person picks one.", ["afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("Onboarding", "App", "Which pages of the onboarding the person has seen, answered or skipped, kept between launches, read from the finished or skipped mark of earlier versions as the first onboarding's pages.", ["dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("OptionalFeatures", "App", "The features a person can try before they are for everyone, each off until they turn it on in Settings, with its name, what it does and where it stands in words, the picks kept on the device between launches, told to whatever listens and never sent anywhere.", ["afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("EnvelopeEncryption", "App", "The data keys every health record is sealed with (AES-256-GCM), kept in the Keychain wrapped to this device's X-Wing (ML-KEM-768 + X25519) key: usually one, more once two of the person's devices that each made one share them, every record opening with the key it names and new ones sealed under the one every device picks alike; and envelopes that carry a key to another device, sealed to its X-Wing key.", ["dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("KeySharing", "App", "The data keys shared between the person's own devices through their private iCloud database (CloudKit), behind a mocked seam: each device publishes its X-Wing public key, and each key a device holds reaches the others only sealed to each one's key, bound to that device and that key; a device that finds another's key makes none of its own, and with no iCloud account a device keeps its own key alone.", ["EnvelopeEncryption", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "Telemetry"]),
    ("PressureHistory", "App", "Every pressure reading the app has taken, never a forecast, sealed and kept on the device, the weather source's with the rest of the hour's weather and its air quality, and queried by time range: at most one a minute, and the barometer's summed up by the hour once 90 days old.", ["BarometerService", "EnvelopeEncryption", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("PressureTrend", "App", "Whether the air pressure is rising, steady or falling, worked out from the readings of the last three and twenty-four hours, and the forecast's largest change over the next day, or that it stays steady.", ["BarometerService"]),
    ("PressureHistogramModule", "App", "How often the air pressure stood in each range over a span of one source's readings, as a histogram: hourly for the weather source, by the minute for the phone's barometer, in the person's unit.", ["BarometerService", "PressureUnits"]),
    ("PressureTimelineModule", "App", "One source's pressure over time as a line chart draws it: the mean in each stretch of time that held a reading, at most 500 points, broken where the history has a gap, in the person's unit; the weather's temperature or relative humidity, or the US Air Quality Index, over time as a line in the same way; the forecast's line, of the pressure or a condition, where the weather's stops; the moments a person selects on the lines, each source's pressure and 3-hour change in one (the forecast's measured from the weather where it has none three hours before), whether it is in the forecast, the temperature, humidity and air quality index in it, its migraines and gap edges, where the barometer moved differently from the weather for hours, the scrub that selects them and says which haptic each move into another calls for, and the start a migraine added at a moment takes, held between the period's start and now, with any migraine logged within an hour of it.", ["BarometerService", "PressureHistory", "PressureUnits"]),
    ("CalloutPlacementModule", "App", "Where the callout of a moment picked on a chart stands over its plot: flush with the edge of the half the moment isn't in, as wide as six tenths of the plot or a widest width, whichever is less, so it keeps its width and place while the finger moves within a half and stays clear of the finger; whether that width is too narrow for the callout's full content; and a callout across the whole plot for the accessibility text sizes.", []),
    ("CalendarService", "App", "How busy each day of the person's calendar is, read on the device from the iPhone's calendars behind a mocked seam once the person lets the app read them: for each day, the hours its timed events book (overlapping ones counted once) and how many timed and all-day events it holds, from when each event takes place alone, never its title, people, place, notes or calendar; nothing kept.", ["afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("WatchMovement", "App", "How much the person's Apple Watch moved, an hour at a time: each whole hour of UTC the watch recorded its accelerometer in, reduced to the seconds recorded, the mean movement in thousandths of gravity, the minutes it lay still and whether it looks worn; the seam over Core Motion's recorder, which records while the app is closed; and the store the iPhone keeps the hours in, each with when it arrived, sealed under the data key, 400 days long, on the device alone.", ["BarometerService", "EnvelopeEncryption", "MigraineLog", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("TrainingSetModule", "App", "The examples the migraine model learns from: one per whole hour that has a weather reading, with the weather's and the barometer's pressure level and its changes over the hours before, in hectopascals, how the weather's pressure, temperature and humidity go on over the day after (from the history, or for the hour of now from the forecast), and how the weather source's temperature, dew point, apparent temperature, humidity, cloud cover, wind and gusts changed over the hours before, and the precipitation with its totals, in fixed units, each air quality value's level and its change over the day before, and the context beyond the weather, worked out on the device: the time of day and the day of the week, weekends and US federal holidays, the day's length, sunrise and sunset where the person was, how far their solar time and the ground's height moved before the hour, how busy their calendar is that day and the next, and, from the Health data the person lets the app read, their sleep and when it fell against their usual, heart, breathing, blood pressure and glucose, activity, noise, daylight and UV, cycle, food and drinks, mindfulness, mood and symptoms over the day before, and the medication doses they logged as taken, the ones on a schedule over the day before and the ones taken as needed only up to a day before the hour, so a dose taken as an attack begins says nothing, and how much their watch moved over the day before and against the same clock hours a day earlier, from the hours that had reached the iPhone by then alone, and what the person had logged by then, of the model's own kind of pain and every other, with the triggers they noted, labelled with whether a migraine started within the hours after and weighed by how much the log says of the hour.", ["CalendarService", "HealthService", "BarometerService", "PressureHistory", "WatchMovement"]),
    ("MigrainePrediction", "App", "How likely a migraine is in the next 24 hours, from the first migraine logged: a Bayesian logistic regression fitted on the device to the person's own training examples from when they began logging (an hour before that only when a migraine followed it), with weak priors from the studies on pressure falls, temperature drops and humidity rises, its mode found by Newton's method and its spread by the Laplace approximation, reading the pressure and the forecast's day ahead, the weather's conditions, the air quality, the context beyond the weather, the Health data and medication doses the person shares, their watch's movement and what they logged from its first fit, each group but the pressure's under a small variance that grows with the attacks logged, its features standardized, the ones missing marked rather than guessed and the ones that never varied left out; the risk, its 80% interval and how sure it is in words, its level against the person's usual chance, no risk at all before the first migraine; whether the weather around now looks like the weather around the person's episodes more than their ordinary days at the same hour do, and what drove it; and the rules of its notifications: asking at most once a day when the risk turns high and is at least an early sign, outside quiet hours that may cross midnight, the night's highest risk asked about once they end, and the day-ahead predictions scored against the entries that followed, which earn a warning ahead once 9 in 10 of the newest 20, on 10 days, are right.", ["CalendarService", "TrainingSetModule", "swiftprng/Distributions"]),
    ("MigraineLog", "App", "Every migraine, or other kind of pain (headache, joint pain and where, back pain, or one the person names), the person has logged, sealed and kept on the device, with what they say came before it (any of eight triggers the app lists, and one of their own, named), read back by time range, its triggers changed when the person says, and removed when logged by mistake; the newest entry in the log another would probably repeat, looked for within a time limit; the wall clock a start is read from; the person's main kind of pain, which the one-tap buttons log; the category each risk model is fitted for (joint pain anywhere one, another kind's name compared without case or spaces); and which kinds a screen shows, every kind or one.", ["EnvelopeEncryption", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks"]),
    ("Hunches", "App", "The rules the person writes about what comes before their pain (one to three conditions on the weather's sea-level pressure, the barometer's, the temperature, the relative humidity or the US Air Quality Index, each its level or its change over 3, 6, 12 or 24 hours against a threshold, all holding at once, about one kind of pain or every kind), sealed under the data key and kept on the device, changed and removed when the person says, a removal leaving a sealed tombstone, and their records as they travel to and from the person's other devices, each the version changed last.", ["MigraineLog", "EnvelopeEncryption", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("InsightsModule", "App", "What tended to come before the person's episodes of one kind of pain, worked out on the device without a server: for each of a short list of named events (the weather's pressure falling or rising, the phone barometer's, a swing in temperature, humidity or gusts, a wet day, poor air, pollen, travel across time zones or heights, a busy calendar day, a public holiday, and from the Health data the person shares: a short night, heart rate variability or resting heart rate or wrist temperature off the person's own usual of the 30 days before, three drinks or more, caffeine well above their usual, half their usual steps, a day of their period), how often it came before an episode against the same hour of the same weekday in pairs of weeks, one to four before and as many after (a symmetric bidirectional case-crossover; one to three for a day of the period, as four weeks is about a cycle), as a conditional odds ratio with its exact 95% interval and one-sided p-value, those passing a Benjamini-Hochberg false discovery rate of 10% kept, strongest first, each rated by how sure it is; below five episodes with data around them, how many can be used, how many wait for the week after them and when, how many have no weather at their hour, and how many can never be compared, most for other episodes too close; from the first episode, an early look at the latest ones, each rare event before them against the person's ordinary days, too early to tell; and how often the person noted each trigger before them.", ["MigraineLog", "Hunches", "TrainingSetModule", "CalendarService"]),
    ("CloudSync", "App", "The person's pressure history and pain log kept the same on each of their devices through their private iCloud database (CloudKit's sync engine), behind a mocked seam: each record as its store keeps it, sealed, with its kind and the hour it is filed in sealed beside it and padded to whole blocks, so only an opaque name, the envelope's layout and the key's identifier are in the clear, the same for every kind; readings kept once each, each entry the version changed last and a deleted one staying deleted; a record under a key the device doesn't hold yet, or of a kind or layout a later version writes, kept until it can be read; never merged into another iCloud account unasked; everything working on the device alone with no account or while iCloud fails, and where syncing stands, in words a screen can show.", ["EnvelopeEncryption", "PressureHistory", "MigraineLog", "Hunches", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "Telemetry"]),
    ("LocalNotificationsModule", "App", "The device's own notifications, the same on the iPhone and the Apple Watch: whether the person allows them, asking with the system's sheet or taking the provisional permission, which shows none, and showing one at once, never pushed.", ["afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("RiskQuestionModule", "App", "The question a notification asks when the risk of a kind of pain turns high, whether it is here now or came around an hour of the night just past, carried in the notification and read back when the person answers; its Yes and No, answered from the lock screen without opening the app, the same on the iPhone and the Apple Watch; the entry a Yes logs, named by the question so one answer given twice, or on both devices, logs it once; the notification that says a Yes wasn't saved, in the words of the device it was given on; and the seam that acts on an answer.", ["LocalNotificationsModule", "MigraineLog", "afluent/Afluent", "mockable/Mockable"]),
    ("RiskWords", "App", "The words for the risk of a kind of pain, the same on the home screen and in Siri's answer: its level, one line on why, how the weather around now compares with the person's own episodes and how sure it is, or what the app still waits for before there is a risk.", ["MigraineLog", "MigrainePrediction", "PressureUnits"]),
    ("MigraineRiskService", "App", "The risk of each kind of pain in the log for the next 24 hours, worked out on the device from the pressure history, the calendar's load and the Health data when the person lets the app read them (read as each model is fitted, never kept), and the log, one model a kind, each learning when its own kind follows and reading every other kind's entries, the triggers noted and the No answers to the app's questions: each refitted each hour, each time its own count changes and when the one kept was fitted to other features, all kept sealed under the data key in one file (one model from an earlier version reads as the migraine's), the risks after each fill and each time a screen asks, none for a kind before its model can be fitted, and, when a kind's risk turns high and is at least an early sign, a local notification asking whether that pain is here, with Yes and No answered from the lock screen (Yes logs it and copies it to Apple Health, or, when it can't be saved, a notification says so; No is kept sealed), at most once a day for each kind, never in the 12 hours after an entry of it nor in the person's quiet hours (22:00 to 08:00 until they pick others), a high risk inside them asked about once they end, and a warning ahead instead only once that kind's day-ahead predictions, scored silently, are right 9 times in 10 over 20 on 10 days, never reading the forecast more than a day ahead, once the person allows it; each risk carries how the weather of the day before and the forecast of the day after compare with the weather around that kind's episodes, and a person who turns it on is told, once a day at most for each kind, when they come to match; and a person who turns it on is told, once a day at most for each hunch they wrote, when it holds now or within the next 12 hours of the forecast.", ["CalendarService", "MigrainePrediction", "TrainingSetModule", "Hunches", "InsightsModule", "PressureUnits", "PressureHistory", "BarometerService", "MigraineLog", "RiskQuestionModule", "LocalNotificationsModule", "EnvelopeEncryption", "HealthService", "MigraineLogging", "LocationService", "WeatherHistory", "WatchMovement", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "Telemetry"]),
    ("IntentSupport", "App", "What the intents of the iPhone app and of the Apple Watch app share, so both wait and speak alike: the gate each intent waits at until its app has registered the stores it keeps on disk; and the words Siri says for a time, for the pressure and its trend in the person's unit, and for how old the weather is. A module of its own because the build reads each app's intents out of one module, which the other app can't link; it holds no intent and no type of one.", ["PressureTrend", "PressureUnits", "afluent/Afluent", "dependencyinjection/DependencyInjection"]),
    ("SiriIntents", "App", "What Siri, Shortcuts, Spotlight and the Action button do with the app, with nothing to set up and without opening it: log pain, now or from an earlier start, asking first when the device is unlocked and it probably repeats an entry; say the risk of the person's main kind of pain once the device is unlocked; and say the air pressure, its trend and the forecast's day ahead.", ["IntentSupport", "RiskWords", "MigraineLog", "MigraineLogging", "MigrainePrediction", "MigraineRiskService", "HealthService", "PressureHistory", "BarometerService", "PressureTrend", "PressureUnits", "HistoryBackfill", "WeatherHistory", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks"]),
    ("HealthService", "App", "Every migraine and headache the person logs, and no other kind of pain, written to Apple Health as a headache, with its time and severity, and removed from it when deleted, and the headaches other apps logged there read back, and, once the person is asked in one sheet, the Health data the predictions may learn from (sleep and its stages, heart rate and its variability, breathing, blood oxygen, blood pressure and glucose, body and wrist temperature, fitness, activity, body mass, noise, daylight and UV, the menstrual cycle, what the person eats and drinks, mindfulness, State of Mind and every symptom Health records), each kind allowed or refused on its own, and the doses logged as taken of the medications the person picks in Health's own sheet, never written, behind a mocked seam over HealthKit; all of it optional, so the app works the same without it.", ["MigraineLog", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("HealthTimelineModule", "App", "The person's nights of sleep and days of heart rate variability over a span, as History's chart of all the weather draws them: a night is the longest session of sleep that ended in a calendar day, from its start to its end with the hours asleep, a day the mean of its samples, and past about three months a mark a week with the mean of its recorded nights or days; nothing where nothing was recorded, the night or day a moment is told, and what was usual then, the median of the 30 days before.", ["HealthService"]),
    ("MigraineLogging", "App", "Logging a migraine with Undo for ten seconds after, the same on every screen that logs one: where it stands, saved, offered for Undo, kept, removed or failed, the work each state waits on, and the copy of each migraine or headache kept or deleted in Apple Health (no other kind), written in order on the shared Health queue once Undo can no longer take it back, the person asked for access the first time, never while a migraine on any screen is still being saved or offered for Undo; and where the triggers of an entry just logged or listed stand, saved, being saved, just changed or not saved, and the save each waits on; the entries whose save failed once no screen showed it, for the app to show and save again; and the removals from Apple Health that failed, kept across launches and tried again.", ["MigraineLog", "HealthService", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks"]),
    ("LocationService", "App", "Roughly where the person is, from the iPhone's location services behind a mocked seam, once they allow it.", ["afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("WeatherHistory", "App", "The weather source's hourly weather at a coarse location (sea-level pressure, temperature, humidity, dew point, apparent temperature, wind, gusts, precipitation and cloud cover, in fixed units), from Open-Meteo's forecast and historical archive, a condition the answer leaves out read as missing at every hour; the same source's forecast of the sea-level pressure and the rest for each hour still to come over the week ahead; and the pure planning of which hours to ask it for.", ["BarometerService", "restservice/RESTServiceURLSession", "restservice/RESTServiceContent", "restservice/URLMacro", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("AirQualityHistory", "App", "The air quality source's hourly air at a coarse location (PM2.5, PM10, ozone, nitrogen dioxide, the US Air Quality Index, and the pollen of alder, birch, grass, mugwort, olive and ragweed where it is modelled, in Europe alone), from Open-Meteo's air quality API, its units checked, a value the answer leaves out read as missing at every hour; the same source's forecast of the air for each hour still to come over the next five days, which the weather's forecast readings can carry.", ["BarometerService", "restservice/RESTServiceURLSession", "restservice/RESTServiceContent", "restservice/URLMacro", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("HistoryBackfill", "App", "Fills the pressure history with the weather source's hourly readings at the last known coarse location, each with the air quality source's air at the hour: on foreground, every fifteen minutes while the app is open, in background refresh, and ninety days back on the first run and once more for hours kept with only their pressure, asking the air quality source alone for hours kept without their air; and compacts the history after the first fill in the foreground and after each background one; each background refresh awaits the work the app gives it, the migraine risk, before it tells the system it is done.", ["BarometerService", "PressureHistory", "LocationService", "WeatherHistory", "AirQualityHistory", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "Telemetry"]),
    ("WatchTransfer", "App", "What travels between the iPhone and the Apple Watch, over WatchConnectivity behind a mocked seam. Migraines logged on the watch, carried to the iPhone's migraine log: on the watch, kept in its own sealed log, sent once Undo's time runs out and again when a transfer fails, and removed once the iPhone's receipt says it kept them; on the iPhone, each one kept once however often it arrives, even after it was deleted, and a receipt sent back. The watch barometer's first reading of each minute, sent in batches to the iPhone's pressure history, where each is kept once. How much the watch moved in each whole hour it recorded, sent when the watch app comes to the front and kept once on the iPhone. And the weather's newest sea-level pressure, its three-hour change, the person's unit, the risk of their main kind of pain and that kind, sent from the iPhone after each fill, each pick of a unit or a main kind and each new risk, by a background refresh before it ends, and in answer to the watch, which asks each time its app opens and is answered after a fill when the weather is old, for the watch to show; pushed to the watch face with priority when it changes what the face shows, while the day's budget lasts; then kept on the watch for its complications, which are asked to draw it again, in the background too. The answer to a question about the risk, given on the watch: a Yes kept and sent as a migraine is, named by the question, and a No sent for the iPhone to keep as it keeps one given there. And the entries logged on the watch in the last two hours, from its screen or by Siri, which either asks about before it logs one that would probably repeat them, kept for the watch's Smart Stack to show, with the last one that couldn't be saved.", ["MigraineLog", "RiskQuestionModule", "MigrainePrediction", "BarometerService", "PressureHistory", "PressureTrend", "PressureUnits", "WatchMovement", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-async-algorithms/AsyncAlgorithms", "swift-clocks/Clocks"]),
    ("Announcements", "App", "What a screen has VoiceOver say when words appear after a tap, on the iPhone and the Apple Watch, behind a mocked seam: that an entry, a change, a deletion or a pick was saved, or that it wasn't.", ["dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("WatchHomeFeature", "App", "The Apple Watch's one screen: the weather's sea-level pressure the iPhone sent, in large type and the person's unit, beside its trend's arrow and over the trend in words that name the pressure and its change in three hours, the risk the iPhone worked out for the main kind of pain as a small badge of words and a symbol, and the large button that logs the main kind of pain the iPhone sent (a migraine before it sends one), with Undo for ten seconds after, and a smaller one that logs another kind, picked in a sheet of large buttons that asks where a joint pain is and the name of a kind the app doesn't list, each asking first when the entry would probably repeat one logged on the watch, there or by Siri, in the last two hours; a turn of the Digital Crown below, where the figure came from and when, how old the weather is once it is old, when the iPhone sent it, and the watch barometer's reading (the barometer's alone as the figure until the iPhone sends one), the first barometer reading of each minute sent to the iPhone while the app is in front, and a button that opens what each symbol on the watch means, with what separates one trend or level from the next. And the watch's side of a question about the risk forwarded from the iPhone: its Yes and No registered, the one the person taps sent on, and a notification that says so when a Yes couldn't be saved.", ["Announcements", "WatchTransfer", "RiskQuestionModule", "LocalNotificationsModule", "BarometerService", "MigraineLog", "MigrainePrediction", "PressureTrend", "PressureUnits", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-clocks/Clocks"]),
    ("PressureWidgetFeature", "App", "The Apple Watch's complications and Smart Stack widget: the trend of the sea-level pressure the iPhone sent, rising, steady or falling, always as an arrow, in the app's colors, and the migraine risk for the next 24 hours, never as one: both named in words on the rectangular face, with the change over three hours, and on the inline one; on the circular and corner faces one alone, the risk when there is one; read from the report the watch app keeps for them, saying how old it is once it is old, and each face one sentence to VoiceOver. And a second widget, one large button that logs the main kind of pain from the Smart Stack without opening the app, and says when it was logged or that it wasn't saved.", ["WatchTransfer", "WatchSiriIntents", "MigraineLog", "MigrainePrediction", "PressureTrend", "PressureUnits", "afluent/Afluent", "dependencyinjection/DependencyInjection"]),
    ("WatchSiriIntents", "App", "What Siri and Shortcuts do with the Apple Watch app, without opening it: log pain starting now, of the kind said or the person's main kind, kept in the watch's log and sent to the iPhone, asking first when it would probably repeat an entry logged on the watch; say the risk of that main kind the iPhone sent last, once the watch is unlocked; and say the air pressure the iPhone sent last and its trend; each saying how old the weather is once it is old, and why when it can't be told. And the intent the Smart Stack's log button runs in the app, which logs the main kind unless it would probably repeat an entry.", ["IntentSupport", "RiskWords", "WatchTransfer", "MigraineLog", "MigrainePrediction", "PressureTrend", "PressureUnits", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-clocks/Clocks"]),
    ("SharingRecord", "App", "What Headfront has shared, recorded on the device as each item went out: each usage event PostHog took, each log line Axiom took, each export of performance data Axiom took and each feature flag check PostHog answered, the JSON as it was sent (the performance data's values written as JSON, as it goes as protobuf) with where it went and when, sealed under the data key in a file out of backups, kept 30 days, at most 2,000 usage events and log lines, 200 exports of performance data and 3,000 flag checks, each kind's cap its own, never synced; read back newest first, exported as JSON and deleted when the person asks.", ["EnvelopeEncryption", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("UsageAnalytics", "App", "How the person uses the app, as typed events (the screens they open, finishing or skipping the introduction, the units they pick, picking quiet hours (never the hours themselves), turning sync on or off), never their pain log, triggers, pressure, location, Health data, risk or anything else about their health, recorded only once they opt in, and nothing recorded, kept or queued until then or after they opt out; kept on the device until delivered, then sent to PostHog without the person's name, account, device or location (each event anonymous, under a random identifier of the app's install drawn again when they opt out).", ["SharingRecord", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "restservice/RESTServiceURLSession", "swift-clocks/Clocks", "swift-distributed-tracing/Instrumentation", "traffluent/Destinations", "traffluent/EventMacros", "traffluent/Events", "traffluent/HTTPDestinations", "traffluent/JSONValues", "traffluent/Persistence", "traffluent/PropertyJSON", "traffluent/Sessions", "traffluent/StandardContext", "traffluent/TrackingPlans", "traffluent/Trackers"]),
    ("RemoteLogging", "App", "What went wrong in the app, sent to Axiom only while the person shares how they use it: each entry the app's own code logged at notice level or above (or info or debug, as a remote flag says), read back from the system's log on the device through OSLogClient, as its composed message (a value the code didn't log as public shows as <private>), with its subsystem, category, level and time and the app's version, the system's version and the kind of device; nothing kept before the person opts in or from before they did, what waits dropped when they opt out, and what a failed send kept for the next try held to a day and 1,000 entries.", ["UsageAnalytics", "SharingRecord", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "restservice/RESTServiceURLSession", "restservice/RESTServiceContent", "restservice/URLMacro", "oslogclient/OSLogClient", "swift-clocks/Clocks", "experimentationservice/FeatureFlags"]),
    ("Telemetry", "App", "How long the app's own work takes and how often it fails, as traces and metrics through Swift's tracing and metrics APIs: a span and a duration for each stage of a long piece of work, and a count of its failures by the error's case, each named by the stage alone and never carrying anything of the person's; nothing recorded unless the app has set up a backend.", ["swift-clocks/Clocks", "swift-distributed-tracing/Tracing", "swift-metrics/Metrics"]),
    ("TelemetryExport", "App", "The backend that sends the app's traces and metrics to Axiom over OTLP/HTTP, only while the person shares how they use the app: spans and metrics recorded on the device, then sent once a minute in OpenTelemetry's protobuf encoding, with the app's version, the system's version and the kind of device, and only the attribute keys Telemetry lists; nothing recorded or kept before the person opts in or after they opt out, and what a failed send kept held to 1,000 spans and points; each export Axiom took recorded on the device for Settings, its values written as JSON.", ["Telemetry", "UsageAnalytics", "SharingRecord", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "restservice/RESTServiceURLSession", "restservice/RESTServiceContent", "restservice/URLMacro", "swift-clocks/Clocks", "swift-distributed-tracing/Tracing", "swift-metrics/CoreMetrics"]),
    ("PostHogFlags", "App", "The app's feature flags as PostHog's project evaluates them, read only while the person shares how they use the app: asked for under the same random identifier of the app's install their usage events carry, with no location looked up and nothing else said of them, kept in memory, and every flag at its default before the first answer, after a failed one with nothing kept, and from the moment they stop sharing; each request PostHog answered recorded on the device for Settings as it was sent.", ["UsageAnalytics", "SharingRecord", "experimentationservice/FeatureFlags", "afluent/Afluent", "dependencyinjection/DependencyInjection", "restservice/RESTServiceURLSession", "restservice/RESTServiceContent", "swift-clocks/Clocks"]),
    ("DesignSystem", "App", "The colors, fonts, spacing and components every screen draws with, for light and dark mode and Dynamic Type: text at the standard iOS sizes, spacing as named relationships that grow with the text, a full-width button for a screen's one main action and compact ones for the rest, cards, headings, notes, a risk's badge, a screen's one reading, rows of choices, a row of chips that scrolls sideways, the line that says a change was saved where it was made, and the width a line reads well at, and the name every screen's words give the device, iPhone or iPad.", []),
    ("TriggerFeature", "App", "The question Home and History ask once an episode is logged, \"Anything that came before it?\": a grid of large toggles, two to a row and one at the accessibility text sizes, one for each trigger the app lists (poor sleep, stress, alcohol, caffeine, a skipped meal, a period, bright light or screens, a strong smell) and Other, which asks for a short name, each saved on the entry as it is tapped, and a short line that says what is saved now, or that the save failed.", ["Announcements", "MigraineLog", "MigraineLogging", "DesignSystem"]),
    ("PainKindFeature", "App", "The question Home asks before it logs another kind of pain, and History's log asks to change an entry's kind, \"What kind of pain?\": large buttons for each kind, then where joint pain is, which the person may skip, or a short name for another kind, with the entry's kind now shown chosen when it changes one.", ["MigraineLog", "DesignSystem"]),
    ("AllWeatherChart", "App", "The chart of all the weather, which History and Home draw while the person tries it: the sea-level pressure, temperature, humidity and US Air Quality Index as lines over each other in one plot, each from its own low to its own high and dashed where it is the forecast, the barometer's where it moved differently from the weather for hours, and the person's sleep and heart rate variability along the foot when they share them in Health, with a mark at each entry logged, the moment selected and the key and words that give the real values; and what History's other charts share with it: the lines of a period's readings and their forecast, how a moment is written and said, and how each kind of pain is marked.", ["MigraineLog", "HealthService", "HealthTimelineModule", "PressureHistory", "PressureHistogramModule", "PressureTimelineModule", "PressureUnits", "BarometerService", "WeatherHistory", "AirQualityHistory", "DesignSystem", "afluent/Afluent", "swift-clocks/Clocks", "Telemetry"]),
    ("HomeFeature", "App", "The home screen, on one iPhone screen at the default text size: the weather source's sea-level pressure now, in large type and the person's preferred unit, over faint contours of its day and the curve of its last day going on dashed over the forecast's next, drawn on as the screen appears, or, while the person tries it, the chart of all the weather over the same two days with a key of symbols and values, one line with the trend's arrow, its change over three hours and the forecast's largest change over the next day and when, or that it stays steady, the risk of the person's main kind of pain for the next 24 hours as a badge with one line on why, or how many more of it to log before there is one, an offer to notify the person when a risk turns high, which they can put away, and Details, which holds the phone barometer's reading (the barometer's alone as the figure until the weather's arrives), the change over a day, which of the person's own days the forecast looks like, how sure the risk is and a line for each other kind logged, with the first barometer reading of each minute recorded into the history, with roughly where it was taken, while it shows, and the one large button that logs the person's main kind of pain, with a smaller one that logs another kind, picked from large buttons (under it, or at the end of the screen at the accessibility text sizes), with an Undo button for a few seconds after, and, once one is logged, large toggles for what came before it; and, when the earlier history and log can't be opened on this device and no key is coming for them, a large button that starts a new history after asking once.", ["AllWeatherChart", "AirQualityHistory", "OptionalFeatures", "PressureTimelineModule", "Announcements", "BarometerService", "PressureHistory", "PressureTrend", "MigraineLog", "MigrainePrediction", "RiskWords", "MigraineRiskService", "HealthService", "MigraineLogging", "LocationService", "WeatherHistory", "PressureUnits", "HistoryBackfill", "KeySharing", "Hunches", "DesignSystem", "TriggerFeature", "PainKindFeature", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-clocks/Clocks"]),
    ("CrashReporting", "App", "Crash reports sent to Sentry only while the person shares how they use the app, with nothing about them: never started before they opt in, and closed, with every report it kept on the device deleted, the moment they opt out; each report cut down to its stack, the app's release, the system's version and the kind of device before it leaves, with no breadcrumbs, screenshots, network requests, tracing or profiling; the SDK behind a mocked seam.", ["dependencyinjection/DependencyInjection", "mockable/Mockable", "sentry-cocoa/Sentry"]),
    ("OnboardingFeature", "App", "The onboarding: how often weather and falling air pressure set off migraines, from the studies cited, what the app does, then motion and location access, each explained and asked for (no motion access on a device without a barometer, such as an iPad, where the pressure comes from the weather and the person's iPhone), whether the person will share how they use the app (crash reports and error logs too), notifications, the Health data, the medications and the calendar for the predictions, sync with the person's other devices and the main kind of pain, each page's way on pinned at the bottom, at launch only the pages the person hasn't seen or decided elsewhere; the list of sources with a link to each; skipped at any page.", ["Announcements", "BarometerService", "LocationService", "MigraineRiskService", "LocalNotificationsModule", "HealthService", "CalendarService", "CloudSync", "MigraineLog", "Onboarding", "UsageAnalytics", "DesignSystem", "afluent/Afluent", "dependencyinjection/DependencyInjection", "restservice/URLMacro", "traffluent/SwiftUITracking", "traffluent/Trackers"]),
    ("HistoryFeature", "App", "The history screen: one chart at a time, picked from a row of chips (the weather source's sea-level pressure, the phone barometer's, the weather's temperature in the person's unit, relative humidity, and the US Air Quality Index with its category in words; and, while the person tries it, all the weather's as lines over each other in one plot, each from its own low to its own high, with their sleep and heart rate variability along its foot when they share them in Health and a key under it holding the real values, whose entries each bring a series forward), over the past day, week, month or all of the history, picked with a segmented control, each a line over a soft fill, the pressure's, temperature's, humidity's and air quality's lines going on as a dashed forecast over the next day or three days for a day or a week, each marking the entries logged in it, each kind of pain in a color and symbol of its own with a key under the chart once more than migraines are marked, behind a button that hides or shows them, with chips under the periods that show one kind of pain alone or every kind; a header over the chart shows its latest value, or the moment under a finger (with haptics) or VoiceOver, and a callout over the chart, on the side away from the finger and changing no layout, shows the moment's value, its other readings a tap away, and once the finger lifts holds it with a button that clears it and one that adds a migraine at that moment after asking when it started (with Undo for ten seconds after, and large toggles for what came before it); then each source's share of the time in at most six ranges of pressure as horizontal bars, closed until opened, and a row that opens every entry logged on a screen of its own, newest first, each named by its kind, beside its symbol, with what came before it in words, buttons in words that change when it started (any past time) and what kind of pain it was, one that adds or edits what came before it with the same toggles, and beside it one that deletes it after asking, each change and deletion said to be done, or not, in the entry's place.", ["AllWeatherChart", "OptionalFeatures", "Announcements", "CalloutPlacementModule", "MigraineLog", "HealthService", "HealthTimelineModule", "MigraineLogging", "PressureHistory", "PressureHistogramModule", "PressureTimelineModule", "PressureUnits", "BarometerService", "WeatherHistory", "AirQualityHistory", "DesignSystem", "TriggerFeature", "PainKindFeature", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-clocks/Clocks", "Telemetry"]),
    ("SummaryWriting", "App", "Writes a summary's facts as a few plain sentences on the device: through Apple's on-device language model where the device has it, told to add no facts and keep every number, and as the template wrote them otherwise, or when the model's words change, drop or add a number, a date or a unit. Nothing leaves the device.", ["dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-log/Logging"]),
    ("InsightsFeature", "App", "The insights screen: one short line that these are patterns, not causes, nor medical advice, with a button that shows how they are worked out; chips that pick a kind of pain; for each kind logged, first what its latest episodes had in common and a compact card for each, its day and figures, tapped open for the day after and how rare its change was; then what tended to come before its episodes, the weather, the calendar and, once the person shares it, their Health data among what is checked, each a card of one sentence with its counts against ordinary days and how sure it is, in the person's units, how many things were checked and how many stood out, or, until enough can be compared, three short lines on how many are logged, why some wait and when patterns can start; then, closed under their counts, the other rare events before the latest episodes and how often the person noted each trigger before them; and the person's own hunches, closed under their count, each a card in short lines of how it held before their episodes and on ordinary days, when it last held and when the forecast says it holds next, written, changed and deleted with large controls in their units, each said to be done where it was made, with a switch to be told when one holds.", ["Announcements", "InsightsModule", "Hunches", "MigraineRiskService", "LocalNotificationsModule", "WeatherHistory", "MigraineLog", "PressureHistory", "BarometerService", "CalendarService", "HealthService", "TrainingSetModule", "PressureUnits", "SummaryWriting", "DesignSystem", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-clocks/Clocks", "Telemetry"]),
    ("SettingsFeature", "App", "The settings screen: a short list of rows, each saying where its setting stands and opening its page: the unit every pressure shows in and the unit every temperature shows in, each picked from two large choices, the person's main kind of pain, which the one-tap buttons log, picked from a large choice for each kind, with a short name for another kind, a large button that asks to read how busy each day of the person's calendar is, with one line on why and what is kept, a large button that asks to read the person's Health data for the predictions, with one line on what and where to change it, a large button that shows Health's list of the person's medications to pick which to read, with how many are read once some are, and, once each is granted, a large switch of the app's own that stops it reading that data, with where to remove the access for good and a button that opens that place, a large switch that syncs the log and the history with the person's other devices, with one line on what it does and where it stands in plain words, whether a high risk asks the person or warns them ahead, with how right the day-ahead predictions have been so far, a large switch, off until turned on, for a notification when the forecast looks like the days of the person's own episodes, once a day at most for each kind, the hours no question goes out in, picked by hour, the switch for usage analytics and the record of what it shared, every usage event, log line and feature flag check as it was sent and the latest performance data with the values it was sent with, each member's plain meaning, its export as JSON and its deletion after asking, a large switch, off until turned on, for each feature the person can try early, large buttons that show the onboarding again and the sources it cites, and the credit for the weather and air quality data, with links.", ["OptionalFeatures", "Announcements", "CalendarService", "HealthService", "MigraineRiskService", "LocalNotificationsModule", "MigrainePrediction", "afluent/Afluent", "PressureUnits", "MigraineLog", "CloudSync", "UsageAnalytics", "SharingRecord", "RemoteLogging", "TelemetryExport", "PostHogFlags", "OnboardingFeature", "DesignSystem", "dependencyinjection/DependencyInjection", "restservice/URLMacro", "traffluent/SwiftUITracking", "traffluent/Trackers", "mockable/Mockable", "swift-clocks/Clocks"]),
    ("SampleData", "App", "A synthetic week of pressure and migraines for trying the screens by hand, drawn from a seed: the weather source's hourly sea-level pressure, dropping sharply over the last 12 hours, the phone barometer's by the minute over the last three hours, and three migraines, one as the drop starts.", ["BarometerService", "swiftprng/SeedTrees"]),
    ("SampleDataDrawer", "App", "The debug drawer's Sample Data entries, in debug builds only: one that seeds the pressure history and the migraine log with a synthetic week and one that clears both, each after asking, and each running to the end whether or not the drawer stays open.", ["SampleData", "BarometerService", "PressureHistory", "MigraineLog", "afluent/Afluent", "debugdrawer/DebugDrawer", "dependencyinjection/DependencyInjection"]),
    ("MedicationEventsDrawer", "App", "The debug drawer's Medication events entry, in debug builds only: every medication dose event Apple Health returns for the last three days, before the app filters them, each with what was logged, its start, end and scheduled times to the second and its schedule type, and its medication named only by a letter in the order it first appears, never by its name; read again on Refresh.", ["HealthService", "MigraineLog", "debugdrawer/DebugDrawer", "dependencyinjection/DependencyInjection"]),
    ("UsageAnalyticsDrawer", "App", "The debug drawer's view of usage analytics, in debug builds only: each record the person consented to, shown in the drawer's Analytics list with its event's properties and the screen it was tracked on.", ["UsageAnalytics", "afluent/Afluent", "debugdrawer/DebugDrawerAnalytics", "traffluent/Events"]),
    ("CrashReportingDrawer", "App", "The debug drawer's Send a test crash report entry, in debug builds only: a non-fatal error named by the time it was sent, through the crash reporter, so the owner can see it reach Sentry, or that crash reporting is off.", ["CrashReporting", "debugdrawer/DebugDrawer", "dependencyinjection/DependencyInjection"]),
    ("RootFeature", "App", "The app's first view: the onboarding until the person has finished or skipped it, then the home, history, insights and settings screens under a compact bar of four tabs, each a symbol over its name, with a card over them for each entry whose save failed after the person left the screen that logged it.", ["OptionalFeatures", "Announcements", "HealthService", "MigraineLog", "MigraineLogging", "HomeFeature", "HistoryFeature", "InsightsFeature", "SettingsFeature", "OnboardingFeature", "Onboarding", "UsageAnalytics", "DesignSystem", "afluent/Afluent", "dependencyinjection/DependencyInjection", "traffluent/SwiftUITracking"]),
]

# Modules only iOS builds: SwiftUI views and what they draw with. Bazel builds them for the
# simulator; the umbrella and the docs leave them out, and a module that depends on one must be one
# too. A test target that depends on one, or on a Bazel label (`//tools/...`), runs in the simulator
# as an ios_unit_test.
IOS_MODULES = ["DesignSystem", "TriggerFeature", "PainKindFeature", "AllWeatherChart", "HomeFeature", "HistoryFeature", "InsightsFeature", "SettingsFeature", "OnboardingFeature", "RootFeature", "SampleDataDrawer", "MedicationEventsDrawer"]
# IOS_MODULES the Apple Watch app (Apps/MigraineTrackerWatch) builds on too: SwiftUI it can draw with on
# watchOS, such as the design tokens. Bazel builds them for iOS and watchOS and skips them on the
# Mac; like every iOS module, the umbrella and the docs leave them out. An iOS module one depends on
# must be in it too, and a watch target can depend on no other iOS module. None here: the watch's
# screen keeps its own copy of DesignSystem's type, colors and gaps (WatchHomeFeature's Fonts.swift).
WATCH_MODULES = []
IOS_MINIMUM = "26.0"
# The watchOS, tvOS and visionOS simulator tests' deployment targets (WATCH_SIMULATOR_TESTS,
# TVOS_SIMULATOR_TESTS, VISIONOS_SIMULATOR_TESTS): PLATFORMS' .watchOS, .tvOS and .visionOS.
WATCHOS_MINIMUM = "26.0"
TVOS_MINIMUM = "18.0"
VISIONOS_MINIMUM = "2.0"

# Example modules, by name from MODULES: code that shows the library in use (a demo app's views, a
# sample server's routes) rather than part of it. They build and test like any module, but
# the umbrella and the docs leave them out,
# so neither they nor their dependencies ship in `import MigraineTracker`. Only executables, test
# targets and other example modules may depend on one. A compiler plugin (MACROS) an example module
# uses is listed here too: plugins ship nothing anyway, and the listing lets only examples use it.
EXAMPLE_MODULES = []

# Modules offered as products of their own but left out of the umbrella, by name from MODULES:
# ones an adopter imports on purpose rather than with `import MigraineTracker`, such as a test-support
# back end (an in-memory store for their tests). Each keeps its library product, its DocC archive
# and its place in the docs; only the generated umbrella doesn't import it.
# SampleData: the debug drawer's synthetic week, which an app has no use for outside it.
# WatchHomeFeature: the watch's screen, which only the watch app shows.
# PressureWidgetFeature: the watch's complications, which only its widget extension shows.
# UsageAnalyticsDrawer: the debug drawer's destination, which only a debug build of the app links.
# CrashReporting: Sentry's SDK, which only the iPhone app starts; the watch, which `import
# MigraineTracker` builds for too, has no consent switch.
# CrashReportingDrawer: the debug drawer's test crash report, which only a debug build of the app
# links. Not in IOS_MODULES, though it draws its drawer section in SwiftUI: DebugDrawer and Sentry
# build on the Mac, so its tests run there rather than in the simulator.
# SiriIntents: the app's intents, which the system runs in the iPhone app alone.
# WatchSiriIntents: the watch app's intents, which the system runs in the watch app alone.
# IntentSupport: what those two modules share.
NON_UMBRELLA_MODULES = ["SampleData", "WatchHomeFeature", "PressureWidgetFeature", "UsageAnalyticsDrawer", "CrashReporting", "CrashReportingDrawer", "SiriIntents", "WatchSiriIntents", "IntentSupport"]

# Library modules that import Swift Testing, by name from MODULES: test helpers adopters add to
# their test targets (a custom Trait, an assertion that records an Issue). Bazel finds Testing only
# on the developer search paths, which rules_swift gives testonly targets alone, so these get them
# too (`always_include_developer_search_paths`), as does their symbol graph extraction for the docs.
# Not `testonly`: their docs and anything shipped that depends on them would have to be as well.
# A module that depends on one is one too, and the umbrella leaves them out (NON_UMBRELLA_MODULES),
# so `import MigraineTracker` never needs Testing. The exception is a package adopters import from test
# targets alone (assertions, architecture rules): list the project's own name here too, and its
# generated umbrella, which then needs Testing itself, imports the others.
TESTING_MODULES = []

# Resources, by target name: a module from MODULES, a test target from TEST_TARGETS, or the
# <X>PerformanceTests target of one in PERFORMANCE_TESTS. Each is a list of (rule, path), the path
# relative to Sources/<name>, Tests/<name> or Tests/<X>/Performance (a file or a directory), and
# the rule SwiftPM's: "process" flattens the files into the bundle's root (keeping a
# localization's `.lproj`), and processes them on Apple platforms as Xcode does; "copy" keeps the
# entry whole, by its last path component. Bazel builds SwiftPM's `<PROJECT>_<name>.bundle` and a
# `Bundle.module` that finds it
# (tools/resources.bzl): in an app's or a test bundle's resources on Apple platforms, in the
# runfiles of `bazel test` and `bazel run` on macOS and Linux. So a module reads its resources
# through `Bundle.module`, and a test target its fixtures the same way (in its swift_test and its
# simulator ios_unit_test alike).
# Apple's privacy manifest is ("copy", "PrivacyInfo.xcprivacy"), at the bundle's root where Apple
# reads it: a module holding one must list it. Firmware modules have none: Embedded Swift has no
# Foundation and no bundles.
# {"Greetings": [("process", "Data/greetings.json"), ("copy", "PrivacyInfo.xcprivacy")],
#  "GreetingsTests": [("copy", "Fixtures")], "GreetingsPerformanceTests": [("copy", "Fixtures")]}
RESOURCES = {"WeatherHistoryTests": [("copy", "Fixtures")], "AirQualityHistoryTests": [("copy", "Fixtures")]}

# Swift sources a generator writes at build time: {module, test target or TEST_SUPPORT: [(name,
# generator label, input labels, output names)]}. Bazel compiles the generator's output, so it never
# goes stale there. A checked-in copy (kept from the template, which SwiftPM builds compile; PT-179) sits at
# <target directory>/Generated/<name>.swift, or with output names Generated/<name>/<output>.swift
# for each. `just sources` refreshes the copies, and <name>_test fails while one differs from what
# the generator writes (tools/generated_sources.bzl). The generator gets the inputs' paths as
# arguments; with no output names it writes the one source to standard output, with them it gets
# the outputs' paths first, before a `--`.
# {"Greetings": [("Phrases", "//tools/phrases", ["//Sources/Greetings:phrases.txt"], [])]}
GENERATED_SOURCES = {}

# Names of GENERATED_SOURCES whose generator runs on a Mac alone (a macOS-only binary). Bazel
# compiles the generator's output for Apple platforms and the checked-in copies elsewhere, and the
# generator and <name>_test are incompatible off Apple OSes, so Linux skips them.
# ["Phrases"]
APPLE_ONLY_GENERATED_SOURCES = []

# Compiler plugins holding macros: (name, group, description, dependencies), whose dependencies
# are packages' products (swift-syntax's) and modules from MODULES: a library holding expansions
# that plugins share, here and in adopters' own `.macro` targets, which keeps its product. Such a
# module runs inside the compiler, so it may not be an iOS module or one in TESTING_MODULES, nor
# reach a plugin through its own dependencies; Bazel builds it in the exec configuration. A plugin is never another plugin's dependency. A plugin of an example
# module, or one depending on an example module, is an example too: list it in EXAMPLE_MODULES.
# A module lists one among its dependencies to offer its
# macros: Bazel takes it as a `plugins` entry of a swift_compiler_plugin, which rules_swift loads for that module and the modules that depend on it
# directly. A plugin is no library: it has no product, no docs and no place in the umbrella, so the
# module that declares the macros is what adopters import. A test target lists one to test its
# expansions: Bazel links `<name>Library`,
# the same sources compiled as a library in the test's package, since rules_swift builds a
# test's plugin dependency for the host and loads it as a plugin, not as a module. (In the
# plugin's own package that library's swiftmodule would collide with the plugin's.)
MACROS = []

# SwiftPM command plugins: (name, verb, description, reason), run with `swift package <verb>`.
# Each is a `.plugin` target with a product of the same name, its sources in Plugins/<name>
# (SwiftPM's default). `reason` is why the plugin writes to the package directory, which SwiftPM
# shows when asking for it (`--allow-writing-to-package-directory` grants it up front); None asks
# for no permissions. Bazel builds none of them: PackagePlugin is SwiftPM's alone, so Plugins/ holds
# no BUILD.bazel. With no root Package.swift there is nothing to declare them in, so check() refuses
# a row.
PLUGINS = []

# Executables: (name, description, dependencies). Each is a swift_binary in Bazel (`bazel run //Sources/<name>`). Keep them thin: the
# code lives in MODULES, where tests can reach it. They are left out of the umbrella and the docs.
EXECUTABLES = [
]

# Test targets. List a target only once its directory holds tests. (name, dependencies)
TEST_TARGETS = [
    ("BarometerServiceTests", ["BarometerService", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("CalloutPlacementModuleTests", ["CalloutPlacementModule", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("CalendarServiceTests", ["CalendarService", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("UsageAnalyticsTests", ["UsageAnalytics", "SharingRecord", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "restservice/RESTServiceURLSession", "restservice/URLMacro", "swift-clocks/Clocks", "swift-log/Logging", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "traffluent/Destinations", "traffluent/Events", "traffluent/Persistence", "swift-system/SystemPackage", "traffluent/Sessions", "traffluent/SwiftUITracking", "traffluent/TrackingPlans", "traffluent/Trackers", "swift-distributed-tracing/Instrumentation"]),
    ("RemoteLoggingTests", ["RemoteLogging", "UsageAnalytics", "SharingRecord", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "oslogclient/OSLogClient", "restservice/RESTServiceURLSession", "restservice/URLMacro", "swift-clocks/Clocks", "swift-log/Logging", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "experimentationservice/FeatureFlags"]),
    ("CrashReportingTests", ["CrashReporting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "sentry-cocoa/Sentry"]),
    ("TelemetryTests", ["Telemetry", TEST_SUPPORT, "swift-clocks/Clocks", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/Metrics", "swift-metrics/MetricsTestKit", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("TelemetryExportTests", ["TelemetryExport", "Telemetry", "UsageAnalytics", "SharingRecord", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "restservice/RESTServiceURLSession", "restservice/URLMacro", "swift-clocks/Clocks", "swift-distributed-tracing/Tracing", "swift-log/Logging", "swift-metrics/CoreMetrics", "swift-metrics/Metrics", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("PostHogFlagsTests", ["PostHogFlags", "UsageAnalytics", "SharingRecord", TEST_SUPPORT, "experimentationservice/FeatureFlags", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "restservice/RESTServiceURLSession", "restservice/URLMacro", "swift-clocks/Clocks", "swift-log/Logging", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("UsageAnalyticsDrawerTests", ["UsageAnalyticsDrawer", "UsageAnalytics", "afluent/Afluent", "debugdrawer/DebugDrawerAnalytics", "traffluent/Events"]),
    ("OnboardingTests", ["Onboarding", TEST_SUPPORT, "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("OptionalFeaturesTests", ["OptionalFeatures", TEST_SUPPORT, "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("PressureUnitsTests", ["PressureUnits", TEST_SUPPORT, "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("EnvelopeEncryptionTests", ["EnvelopeEncryption", TEST_SUPPORT, "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("KeySharingTests", ["KeySharing", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "Telemetry", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/MetricsTestKit", "swift-metrics/Metrics"]),
    ("PressureHistoryTests", ["PressureHistory", "BarometerService", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("PressureTrendTests", ["PressureTrend", "BarometerService", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("PressureHistogramModuleTests", ["PressureHistogramModule", "BarometerService", "PressureUnits", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("PressureTimelineModuleTests", ["PressureTimelineModule", "PressureHistory", "BarometerService", "PressureUnits", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("HealthTimelineModuleTests", ["HealthTimelineModule", "HealthService", "TrainingSetModule", "InsightsModule", "PressureHistory", "BarometerService", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("TrainingSetModuleTests", ["WatchMovement", "CalendarService", "HealthService", "TrainingSetModule", "PressureHistory", "BarometerService", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("MigrainePredictionTests", ["BarometerService", "CalendarService", "HealthService", "MigrainePrediction", "PressureHistory", "TrainingSetModule", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("MigraineRiskServiceTests", ["LocalNotificationsModule", "WatchMovement", "MigraineLogging", "Hunches", "InsightsModule", "PressureUnits", "CalendarService", "HealthService", "LocationService", "WeatherHistory", "MigraineRiskService", "RiskQuestionModule", "MigrainePrediction", "TrainingSetModule", "PressureHistory", "BarometerService", "MigraineLog", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "Telemetry", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/MetricsTestKit", "swift-metrics/Metrics"]),
    ("LocalNotificationsModuleTests", ["LocalNotificationsModule"]),
    ("RiskQuestionModuleTests", ["RiskQuestionModule", "LocalNotificationsModule", "MigraineLog"]),
    ("InsightsModuleTests", ["InsightsModule", "Hunches", "MigraineLog", "MigrainePrediction", "TrainingSetModule", "CalendarService", "HealthService", "PressureHistory", "BarometerService", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("CloudSyncTests", ["CloudSync", "PressureHistory", "MigraineLog", "Hunches", "BarometerService", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-concurrency-extras/ConcurrencyExtras", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "Telemetry", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/MetricsTestKit", "swift-metrics/Metrics"]),
    ("WatchMovementTests", ["WatchMovement", "MigraineLog", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("SharingRecordTests", ["SharingRecord", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("HunchesTests", ["Hunches", "MigraineLog", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("MigraineLogTests", ["MigraineLog", "EnvelopeEncryption", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("HealthServiceTests", ["HealthService", "MigraineLog", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("MigraineLoggingTests", ["MigraineLogging", "MigraineLog", "HealthService", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("RiskWordsTests", ["RiskWords", "MigraineLog", "MigrainePrediction", "PressureUnits", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("IntentSupportTests", ["IntentSupport", "PressureTrend", "PressureUnits", "afluent/Afluent", "dependencyinjection/DependencyInjection"]),
    ("SiriIntentsTests", ["SiriIntents", "IntentSupport", "PressureTrend", "MigraineLog", "MigraineLogging", "MigrainePrediction", "MigraineRiskService", "HealthService", "PressureHistory", "BarometerService", "PressureUnits", "HistoryBackfill", "WeatherHistory", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks"]),
    ("WatchTransferTests", ["WatchTransfer", "WatchMovement", "RiskQuestionModule", "MigraineLog", "MigrainePrediction", "BarometerService", "PressureHistory", "PressureTrend", "PressureUnits", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("WatchHomeFeatureTests", ["LocalNotificationsModule", "Announcements", "WatchHomeFeature", "WatchTransfer", "RiskQuestionModule", "BarometerService", "MigraineLog", "MigrainePrediction", "PressureTrend", "PressureUnits", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "viewinspector/ViewInspector"]),
    ("PressureWidgetFeatureTests", ["PressureWidgetFeature", "WatchSiriIntents", "WatchTransfer", "MigraineLog", "MigrainePrediction", "PressureTrend", "PressureUnits", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "viewinspector/ViewInspector"]),
    ("WatchSiriIntentsTests", ["WatchSiriIntents", "IntentSupport", "WatchTransfer", "MigraineLog", "MigrainePrediction", "PressureUnits", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks"]),
    # The faces' snapshots, in the iOS simulator: swift-snapshot-testing draws no images on watchOS,
    # so they can't sit in PressureWidgetFeatureTests, which runs there.
    ("PressureWidgetFeatureSnapshotTests", ["PressureWidgetFeature", "MigraineLog", "WatchTransfer", "MigrainePrediction", "PressureUnits", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "//tools/snapshots:BazelSnapshotTesting"]),
    ("DesignSystemTests", ["DesignSystem", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "viewinspector/ViewInspector"]),
    ("HomeFeatureTests", ["AllWeatherChart", "AirQualityHistory", "OptionalFeatures", "PressureTimelineModule", "LocalNotificationsModule", "Announcements", "HomeFeature", "Hunches", "DesignSystem", "BarometerService", "EnvelopeEncryption", "PressureHistory", "PressureTrend", "MigraineLog", "MigraineLogging", "MigrainePrediction", "RiskWords", "MigraineRiskService", "HealthService", "LocationService", "WeatherHistory", "PressureUnits", "HistoryBackfill", "KeySharing", TEST_SUPPORT, "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "viewinspector/ViewInspector", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "//tools/snapshots:BazelSnapshotTesting"]),
    ("LocationServiceTests", ["LocationService", TEST_SUPPORT, "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("OnboardingFeatureTests", ["Announcements", "LocalNotificationsModule", "OnboardingFeature", "DesignSystem", "Onboarding", "BarometerService", "LocationService", "MigraineRiskService", "HealthService", "CalendarService", "CloudSync", "MigraineLog", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "UsageAnalytics", "traffluent/Events", "traffluent/SwiftUITracking", "traffluent/TrackerTesting", "traffluent/Trackers", "//tools/snapshots:BazelSnapshotTesting"]),
    ("HistoryFeatureTests", ["AllWeatherChart", "CalloutPlacementModule", "HealthTimelineModule", "OptionalFeatures", "Announcements", "HistoryFeature", "PainKindFeature", "DesignSystem", "MigraineLog", "HealthService", "MigraineLogging", "PressureHistory", "PressureHistogramModule", "PressureTimelineModule", "PressureUnits", "BarometerService", "WeatherHistory", "AirQualityHistory", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "//tools/snapshots:BazelSnapshotTesting", "Telemetry", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/MetricsTestKit", "swift-metrics/Metrics"]),
    ("SummaryWritingTests", ["SummaryWriting", TEST_SUPPORT, "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("InsightsFeatureTests", ["Announcements", "LocalNotificationsModule", "InsightsFeature", "DesignSystem", "InsightsModule", "Hunches", "MigraineRiskService", "WeatherHistory", "SummaryWriting", "MigraineLog", "PressureHistory", "BarometerService", "CalendarService", "HealthService", "TrainingSetModule", "PressureUnits", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "//tools/snapshots:BazelSnapshotTesting", "Telemetry", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/MetricsTestKit", "swift-metrics/Metrics"]),
    ("SettingsFeatureTests", ["OptionalFeatures", "Announcements", "LocalNotificationsModule", "SharingRecord", "RemoteLogging", "TelemetryExport", "PostHogFlags", "CalendarService", "HealthService", "CloudSync", "MigraineRiskService", "MigrainePrediction", "SettingsFeature", "DesignSystem", "PressureUnits", "MigraineLog", "OnboardingFeature", "Onboarding", "BarometerService", "LocationService", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "UsageAnalytics", "traffluent/Events", "traffluent/SwiftUITracking", "traffluent/TrackerTesting", "traffluent/Trackers", "//tools/snapshots:BazelSnapshotTesting"]),
    ("WeatherHistoryTests", ["WeatherHistory", "BarometerService", TEST_SUPPORT, "restservice/RESTServiceURLSession", "restservice/URLMacro", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-log/Logging", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("WeatherHistoryLiveTests", ["WeatherHistory", "BarometerService", "restservice/RESTServiceURLSession", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-log/Logging"]),
    ("AirQualityHistoryTests", ["AirQualityHistory", "BarometerService", TEST_SUPPORT, "restservice/RESTServiceURLSession", "restservice/URLMacro", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-log/Logging", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("AirQualityHistoryLiveTests", ["AirQualityHistory", "BarometerService", "restservice/RESTServiceURLSession", "afluent/Afluent", "dependencyinjection/DependencyInjection", "swift-log/Logging"]),
    ("HistoryBackfillTests", ["HistoryBackfill", "BarometerService", "WatchTransfer", "MigraineLog", "MigrainePrediction", "PressureUnits", "PressureHistory", "LocationService", "WeatherHistory", "AirQualityHistory", TEST_SUPPORT, "restservice/RESTServiceURLSession", "restservice/URLMacro", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-log/Logging", "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling", "Telemetry", "swift-distributed-tracing/InMemoryTracing", "swift-distributed-tracing/Tracing", "swift-metrics/MetricsTestKit", "swift-metrics/Metrics"]),
    ("SampleDataTests", ["SampleData", "BarometerService", "PressureTrend", TEST_SUPPORT, "swift-property-based/PropertyBased", "swiftprng/Generators", "swiftprng/Sampling"]),
    ("SampleDataDrawerTests", ["SampleDataDrawer", "SampleData", "BarometerService", "PressureHistory", "MigraineLog", "afluent/Afluent", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector"]),
    ("MedicationEventsDrawerTests", ["MedicationEventsDrawer", "HealthService", "MigraineLog", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector"]),
    ("CrashReportingDrawerTests", ["CrashReportingDrawer", "CrashReporting", "dependencyinjection/DependencyInjection", "mockable/Mockable"]),
    ("RootFeatureTests", ["OptionalFeatures", "AllWeatherChart", "HistoryFeature", "LocalNotificationsModule", "Announcements", "TrainingSetModule", "DesignSystem", "swiftprng/SeedTrees", "Hunches", "CalendarService", "SettingsFeature", "CloudSync", "KeySharing", "RootFeature", "HomeFeature", "InsightsFeature", "SummaryWriting", "Onboarding", "BarometerService", "PressureHistory", "MigraineLog", "MigraineLogging", "MigraineRiskService", "MigrainePrediction", "HealthService", "LocationService", "WeatherHistory", "AirQualityHistory", "PressureUnits", "HistoryBackfill", "afluent/Afluent", "afluent/AfluentTesting", "dependencyinjection/DependencyInjection", "mockable/Mockable", "swift-clocks/Clocks", "swift-concurrency-extras/ConcurrencyExtras", "viewinspector/ViewInspector", "swift-snapshot-testing/SnapshotTesting", "xctest-dynamic-overlay/IssueReportingTestSupport", "UsageAnalytics", "traffluent/Events", "traffluent/SwiftUITracking", "traffluent/TrackerTesting", "traffluent/Trackers", "//tools/snapshots:BazelSnapshotTesting"]),
]

# Executables a test target runs as child processes, by test target name, each by name from
# EXECUTABLES: {"<Target>": ["<Executable>"]}. Bazel puts each in the target's swift_test's runfiles
# (`data`) and sets an environment variable named after it to its path there, relative to the
# directory the test runs in (`env`). Not for a simulator or speed-reliant target, which can't start a
# process of the host.
TEST_EXECUTABLES = {}

# Test targets that read this repository's own Swift sources (an architecture or lint-style test) or
# DocC pages (one that compares a page with what it documents), by name. Bazel runs a test from its
# runfiles, not the checkout, so the target's swift_test gets there (`data`) the Swift files of every
# module, compiler plugin, executable and test target (its own and Performance/ ones too) and of the
# test-support module, and the Markdown pages of each module's and executable's `.docc` catalog, at
# their paths from the root, and the test runs in that root. An edit to any of them reruns it.
# Tests/CompileFailures is no test target, so its fixtures, which break on purpose, stay out.
# MODULE.bazel, which marks the root, comes with them.
# Xcode does too: the target's bundle links tools/run_from_workspace.c, which moves it to the root.
# Not for a target the simulator alone runs, and a target's Performance/ tests don't get them.
SOURCE_READING_TESTS = []

# The modules the test-support target depends on (fixtures are usually written against the
# vocabulary module). Empty is fine.
TEST_SUPPORT_DEPENDENCIES = []

# Bazel test sizes above the default "small" (60 s timeout), for suites whose solo run takes more
# than about 15 s on a laptop or 30 s on a four-core CI runner, and so can pass 60 s when other
# tests load the machine. "medium" is 300 s, "large" 900 s, "enormous" 3600 s. The size is the
# only way to give CI more time: Bazel puts the timeout in each test's environment (TEST_TIMEOUT),
# so a --test_timeout on CI alone gives its tests keys the Mac's results never match.
TEST_SIZES = {name: "medium" for name in [
    "MigraineRiskServiceTests",
    "TrainingSetModuleTests",
]} | {
    # The screens' snapshot targets, on CI's three-core runner (run 51535860308): before the tests
    # start, 60 to 120 s installing and launching the host; then the tests, about 2.5 times as long
    # as on a Mac (Home's 248 in 160 s, Settings' 126 in 171 s, Insights' 130 in 135 s, Onboarding's
    # run 255 s in all); then 60 s for xcodebuild, which doesn't exit after Swift Testing's last line
    # until the runner stops it. Home took 341 s and Settings 315 s, over medium's 300 s.
    name: "large" for name in [
        "HomeFeatureTests",
        "InsightsFeatureTests",
        "OnboardingFeatureTests",
        "PressureWidgetFeatureSnapshotTests",
        "RootFeatureTests",
        "SettingsFeatureTests",
    ]
} | {
    # 157 tests in 811 s on CI (217 s on a Mac), one iPad case of them stalled for 350 s, past
    # large's 900 s with the host's launch and xcodebuild's minute. Rejected: splitting the target
    # (its suites share one hosted screen and fixtures), which would build and boot the simulator
    # twice.
    "HistoryFeatureTests": "enormous",
}

# Test targets whose speed-reliant tests live in Performance/ under the target's directory: tests
# that pass only if the code is fast enough, because they bound their own wall-clock time
# (ContinuousClock) or run a large or adversarial input under a `.timeLimit` meant to catch a
# complexity regression. Each is built as a target of its own, performance_target(name), with the
# same dependencies, in the same Bazel package. `--config=release` builds and runs only those:
# every other test target and test library is tagged RELEASE_EXCLUDED_TAG, which .bazelrc filters
# out under release. Debug runs both. A `.timeLimit` that only guards a small input against a hang
# does not make a test speed-reliant.
PERFORMANCE_TESTS = [
    "InsightsModuleTests",
    "MigrainePredictionTests",
]

# Performance tests run up to their suites' `.timeLimit`s, which in debug, where each bound is a
# looser one for an unoptimized build, reach 10 minutes (ScreenLoadPerformanceTests), past medium's
# 300 s, so their targets get "large" (900 s).
PERFORMANCE_TEST_SIZE = "large"

# The tag .bazelrc's release config filters out of builds and tests (see PERFORMANCE_TESTS).
RELEASE_EXCLUDED_TAG = "debug-only"

# The tag every simulator test carries: one unit of the `simulator` resource, of which .bazelrc
# declares one (--local_resources=simulator=1), so simulator tests run one at a time while compiles
# and Mac tests run beside them. Each boots a simulator of its own, and run all at once they swamp
# the machine. Rejected: `exclusive`, which also runs each alone but after every other action, so
# the run turns serial.
SIMULATOR_TEST_TAG = "resources:simulator:1"

# The `env` entry every simulator test carries: its suites run one at a time. Swift Testing runs a
# target's suites in parallel, and `.serialized` orders only the tests inside one suite, so two
# suites' hosted views, or their swaps of the process-wide main serial executor
# (withMainSerialExecutor), would overlap and fail a test now and then. The variable is Swift
# Testing's own and experimental: move to its replacement when it gets one. Rejected: one parent
# `.serialized` suite per target, which every new suite would have to remember to join.
SERIAL_SUITES_ENV = '"SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH": "1"'

# Keep in step with .bazelrc's --macos_minimum_os.
PLATFORMS = '[.macOS(.v26), .iOS(.v26), .watchOS(.v26)]'
MACOS_MINIMUM = "26.0"

# The Swift the project builds with. SWIFT is the floor: every manifest's swift-tools-version, CI's
# swift:<SWIFT> and swift-bazel:<SWIFT>-<bazel> images, the Docker image's base and the minimum the
# docs state. SWIFT_TOOLCHAIN is the swift.org release swiftly installs where Xcode's toolchain falls
# short.
# To raise the floor, change both and run `just modules`: it writes them into the generated
# manifests and replaces the previous ones in SWIFT_SITES. CI needs a swift-bazel image of the new
# version (the project template's ci-image/build.sh publishes them).
SWIFT = "6.4"
SWIFT_TOOLCHAIN = "6.4.3"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The files that name SWIFT or SWIFT_TOOLCHAIN besides the ones generated here, as globs from the
# root; each is also looked for under templates/<piece>/, where the project template keeps the
# optional pieces' files. A missing one is skipped.
SWIFT_SITES = [
    "Fuzz/Package.swift", "Explore/Package.swift", "Examples/Package.swift",
    ".github/workflows/*.yml", "Dockerfile", "justfile",
    "scripts/fuzz.py", "Explore/build.sh", "tools/embedded-swift", "tools/swift_rules.bzl",
    "README.md", "AGENTS.md", "docs/agents/*.md", ".github/README.md", ".github/docs/*.md", "Fuzz/README.md", "Explore/README.md", "Examples/README.md",
]


def swift_version_bzl():
    return (
        '"""GENERATED by scripts/modules.py (SWIFT, SWIFT_TOOLCHAIN) — edit them there, then run `just modules`."""\n\n'
        "# The Swift versions the files in SWIFT_SITES name: the next `just modules` replaces these there\n"
        "# when scripts/modules.py declares others.\n"
        f'SWIFT = "{SWIFT}"\n'
        f'SWIFT_TOOLCHAIN = "{SWIFT_TOOLCHAIN}"\n'
    )


def recorded_swift(root):
    """The (SWIFT, SWIFT_TOOLCHAIN) that tools/swift_version.bzl under `root` records, or None."""
    path = os.path.join(root, "tools", "swift_version.bzl")
    if not os.path.isfile(path):
        return None
    with open(path) as file:
        values = dict(re.findall(r'^(SWIFT|SWIFT_TOOLCHAIN) = "([^"]*)"$', file.read(), re.MULTILINE))
    return values.get("SWIFT"), values.get("SWIFT_TOOLCHAIN")


def swift_sites(root):
    paths = set()
    for site in SWIFT_SITES:
        paths.update(glob.glob(os.path.join(root, site)))
        paths.update(glob.glob(os.path.join(root, "templates", "*", site)))
    return sorted(paths)


def replace_swift(root, old, new):
    """Replaces the versions `old` with `new`, both (SWIFT, SWIFT_TOOLCHAIN), in every file of
    SWIFT_SITES under `root`, in one pass, so a replacement is never matched again. A version matches
    only whole, never inside a longer one (1.2 isn't replaced in 1.2.3 or 11.2).

    Returns the paths it changed."""
    replacements = {o: n for o, n in zip(old, new) if o and n and o != n}
    if not replacements:
        return []
    versions = "|".join(re.escape(o) for o in sorted(replacements, key=len, reverse=True))
    pattern = re.compile(rf"(?<![\w.])(?:{versions})(?!\w|\.\d)")
    changed = []
    for path in swift_sites(root):
        with open(path) as file:
            text = file.read()
        replaced = pattern.sub(lambda match: replacements[match.group(0)], text)
        if replaced != text:
            with open(path, "w") as file:
                file.write(replaced)
            changed.append(path)
    return changed


def performance_target(name):
    """The speed-reliant target split from test target `name`: FlowsTests -> FlowsPerformanceTests."""
    return name.removesuffix("Tests") + "PerformanceTests"


def duplicate_definitions():
    """The top-level names this file assigns or defines more than once, sorted.

    A template update merges a table the template adds (`MACROS = []`) as a clean insertion even
    when the project already defines it elsewhere in the file, and the later assignment wins, so
    the check reads the source rather than the values.
    """
    with open(__file__) as file:
        tree = ast.parse(file.read())
    counts = collections.Counter()
    for node in tree.body:
        if isinstance(node, (ast.FunctionDef, ast.ClassDef)):
            counts[node.name] += 1
        elif isinstance(node, ast.Assign):
            counts.update(target.id for target in node.targets if isinstance(target, ast.Name))
        elif isinstance(node, ast.AnnAssign) and isinstance(node.target, ast.Name):
            counts[node.target.id] += 1
    return sorted(name for name, count in counts.items() if count > 1)


# Apple's privacy manifest, which a module that calls a required-reason API or collects data ships
# at the root of its resource bundle (RESOURCES).
PRIVACY_MANIFEST = "PrivacyInfo.xcprivacy"


def performance_parent(name):
    """The PERFORMANCE_TESTS target whose speed-reliant target is `name`, or None."""
    return next((test for test in PERFORMANCE_TESTS if performance_target(test) == name), None)


def resources_directory(name):
    """Where RESOURCES' paths for target `name` start: Tests/<X>/Performance for X's speed-reliant
    target, Tests/<name> for a test target, else Sources/<name>."""
    if performance_parent(name):
        return f"Tests/{performance_parent(name)}/Performance"
    return f"Tests/{name}" if name in [t[0] for t in TEST_TARGETS] else f"Sources/{name}"


def resources_target(name):
    """The name of target `name`'s module_resources call in its package's BUILD.bazel: a
    speed-reliant target's sits in its test target's package, beside that one's."""
    return "PerformanceResources" if performance_parent(name) else "Resources"


def check_resources(names):
    """RESOURCES names modules by `names`, test targets or their speed-reliant targets, each entry a
    "process" or "copy" of a path that exists under the target, none listed twice or inside
    another, a test target's none under Performance/; and a module holding a privacy manifest
    lists it."""
    tests = [t[0] for t in TEST_TARGETS]
    for name, entries in RESOURCES.items():
        if name.endswith("PerformanceTests") and name not in names + tests:
            assert performance_parent(name), \
                f"RESOURCES names {name}, but no test target in PERFORMANCE_TESTS has a speed-reliant target of that name"
        else:
            assert name in names or name in tests, f"RESOURCES names {name}, which is neither a module nor a test target"
        directory = resources_directory(name)
        paths = [path for _, path in entries]
        for rule, path in entries:
            assert rule in ("process", "copy"), f"RESOURCES gives {directory}/{path} the rule {rule!r}: use \"process\" or \"copy\""
            assert path == os.path.normpath(path) and not os.path.isabs(path) and not path.startswith(".."), \
                f"RESOURCES lists {path!r} for {name}: give a path inside {directory}, without ./, ../ or a trailing /"
            assert os.path.exists(os.path.join(ROOT, directory, path)), \
                f"RESOURCES lists {directory}/{path}, which doesn't exist"
            assert not (name in tests and (path == "Performance" or path.startswith("Performance/"))), \
                f"RESOURCES lists {directory}/{path}, in the speed-reliant tests' directory, which the test target leaves out"
            assert paths.count(path) == 1, f"RESOURCES lists {directory}/{path} more than once"
            outer = [other for other in paths if path.startswith(other + "/")]
            assert not outer, f"RESOURCES lists {directory}/{path} inside {directory}/{outer[0]}, which it lists too"
    for name in names:
        if os.path.isfile(os.path.join(ROOT, "Sources", name, PRIVACY_MANIFEST)):
            assert PRIVACY_MANIFEST in [path for _, path in RESOURCES.get(name, [])], (
                f"Sources/{name} holds a {PRIVACY_MANIFEST} that RESOURCES doesn't list, so it would ship in no bundle: "
                f"add (\"copy\", \"{PRIVACY_MANIFEST}\") to RESOURCES[\"{name}\"]")


def generated_copies(name):
    """The checked-in copies of target `name`'s generated sources (GENERATED_SOURCES), each path
    relative to the target's directory."""
    return [f"Generated/{source}/{out}.swift" for source, _, _, outs in GENERATED_SOURCES.get(name, []) for out in outs] \
        + [f"Generated/{source}.swift" for source, _, _, outs in GENERATED_SOURCES.get(name, []) if not outs]


def check_generated_sources(names, tests):
    every = [source for sources in GENERATED_SOURCES.values() for source, _, _, _ in sources]
    assert len(APPLE_ONLY_GENERATED_SOURCES) == len(set(APPLE_ONLY_GENERATED_SOURCES)), \
        "APPLE_ONLY_GENERATED_SOURCES names a source twice"
    for source in APPLE_ONLY_GENERATED_SOURCES:
        assert source in every, (
            f"APPLE_ONLY_GENERATED_SOURCES names {source}, which GENERATED_SOURCES doesn't, so no checked-in "
            "copies stand in for it off Apple OSes: list it in GENERATED_SOURCES, or leave it out")
    for name, sources in GENERATED_SOURCES.items():
        assert name in names + tests + [TEST_SUPPORT], \
            f"GENERATED_SOURCES names {name}, which is neither a module, a test target nor {TEST_SUPPORT}"
        assert name not in PERFORMANCE_TESTS, \
            f"GENERATED_SOURCES names {name}, whose Performance/ target would compile the copies: generate them into a module"
        assert name not in IOS_MODULES, f"GENERATED_SOURCES names the iOS module {name}, which only the simulator builds"
        assert sources, f"GENERATED_SOURCES gives {name} no sources: list at least one, or leave {name} out"
        given = [source for source, _, _, _ in sources]
        assert len(given) == len(set(given)), f"GENERATED_SOURCES names a source of {name} twice"
        for source, generator, _, outs in sources:
            assert re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", source), \
                f"GENERATED_SOURCES gives {name} the source {source!r}, which isn't a Bazel target's plain name"
            assert generator.startswith("//") or generator.startswith(":"), \
                f"GENERATED_SOURCES gives {source} the generator {generator!r}, which isn't a Bazel label"
            assert len(outs) == len(set(outs)), f"GENERATED_SOURCES names an output of {source} twice"
        directory = ("Sources/" if name in names else "Tests/") + name
        for copy in generated_copies(name):
            assert os.path.isfile(os.path.join(ROOT, directory, copy)), (
                f"GENERATED_SOURCES declares {directory}/{copy}, SwiftPM's copy, which doesn't exist: create it "
                "(an empty file will do), then `just modules` and `just sources`")


def generated_bazel(name):
    """Target `name`'s generated sources in its BUILD.bazel (GENERATED_SOURCES): the load and the
    generated_swift_source calls, or nothing."""
    sources = GENERATED_SOURCES.get(name, [])
    if not sources:
        return "", ""
    rules = ""
    for source, generator, inputs, outs in sources:
        inputs_attr = "    srcs = [\n" + "".join(f'        "{i}",\n' for i in inputs) + "    ],\n" if inputs else ""
        outs_attr = "    outs = [\n" + "".join(f'        "{o}",\n' for o in outs) + "    ],\n" if outs else ""
        copy = f"Generated/{source}/" if outs else f"Generated/{source}.swift"
        rules += (
            f"# {copy} is SwiftPM's copy (GENERATED_SOURCES in scripts/modules.py); Bazel compiles the\n"
            "# generator's output, and `just sources` refreshes the copy.\n"
            f'generated_swift_source(\n    name = "{source}",\n    generator = "{generator}",\n{inputs_attr}{outs_attr}'
            + ("    apple_only = True,\n" if source in APPLE_ONLY_GENERATED_SOURCES else "")
            + f'    tags = ["{RELEASE_EXCLUDED_TAG}"],\n)\n\n'
        )
    return 'load("//tools:generated_sources.bzl", "generated_swift_source")\n', rules


def swift_srcs(name):
    """The `srcs` expression of target `name`'s sources: every .swift file but those in its DocC
    catalog, and with generated sources (GENERATED_SOURCES), the generators' outputs in place of the
    checked-in copies under Generated/."""
    # A catalog's .swift files are tutorial listings (`@Code`), resources DocC reads; SwiftPM
    # leaves a .docc directory out of the sources too.
    sources = GENERATED_SOURCES.get(name, [])
    if not sources:
        return 'glob(["**/*.swift"], exclude = ["*.docc/**"])'
    # allow_empty: a target whose only sources are generated (a test target of the docs' examples)
    # has nothing left once its copies are excluded.
    everywhere = [s for s, _, _, _ in sources if s not in APPLE_ONLY_GENERATED_SOURCES]
    apple = [(s, outs) for s, _, _, outs in sources if s in APPLE_ONLY_GENERATED_SOURCES]
    text = 'glob(["**/*.swift"], exclude = ["*.docc/**", "Generated/**"], allow_empty = True)'
    if everywhere:
        text += " + [" + ", ".join(f'":{s}"' for s in everywhere) + "]"
    if apple:
        # The generators' outputs on Apple OSes, the checked-in copies elsewhere
        # (APPLE_ONLY_GENERATED_SOURCES), as bazel_deps selects Apple-only packages.
        outputs = "".join(f'            ":{s}",\n' for s, _ in apple)
        keys = "".join(f'        "@platforms//os:{os_name}": [\n{outputs}        ],\n' for os_name in APPLE_OSES)
        copies = "".join(f'            "{copy}",\n' for s, outs in apple
                         for copy in ([f"Generated/{s}/{o}.swift" for o in outs] if outs else [f"Generated/{s}.swift"]))
        text += f' + select({{\n{keys}        "//conditions:default": [\n{copies}        ],\n    }})'
    return text


def language_features(name):
    """Target `name`'s (kind, feature) pairs, kind "experimental" or "upcoming", in table order: its
    own (EXPERIMENTAL_FEATURES, UPCOMING_FEATURES), or a speed-reliant target's parent's."""
    name = performance_parent(name) or name
    return ([("experimental", f) for f in EXPERIMENTAL_FEATURES.get(name, [])]
            + [("upcoming", f) for f in UPCOMING_FEATURES.get(name, [])])


def check_sdk_frameworks(names):
    for name, frameworks in SDK_FRAMEWORKS.items():
        assert name in names, f"SDK_FRAMEWORKS names unknown module {name}"
        assert name not in IOS_MODULES + EXAMPLE_MODULES, f"SDK_FRAMEWORKS names {name}, whose BUILD.bazel takes no link flags"
        assert frameworks, f"SDK_FRAMEWORKS gives {name} no frameworks: list at least one, or leave {name} out"


def linkopts_attr(name):
    """The `linkopts` naming target `name`'s SDK_FRAMEWORKS on Apple platforms, or nothing."""
    frameworks = SDK_FRAMEWORKS.get(name, [])
    if not frameworks:
        return ""
    flags = "".join(f'            "-framework",\n            "{framework}",\n' for framework in frameworks)
    return (
        "    # Named to the linker for rules_apple, which looks for them there (SDK_FRAMEWORKS in scripts/modules.py).\n"
        "    linkopts = select({\n"
        '        "@platforms//os:linux": [],\n'
        f'        "//conditions:default": [\n{flags}        ],\n'
        "    }),\n"
    )


def check_language_features(names):
    tests = [t[0] for t in TEST_TARGETS]
    for table, features in [("EXPERIMENTAL_FEATURES", EXPERIMENTAL_FEATURES), ("UPCOMING_FEATURES", UPCOMING_FEATURES)]:
        for name, listed in features.items():
            assert name in names + tests, f"{table} names {name}, which is neither a module nor a test target"
            assert listed, f"{table} gives {name} no features: list at least one, or leave {name} out"
            for feature in listed:
                # A name the compiler knows, optionally with a mode (Name=mode).
                assert re.fullmatch(r"[A-Za-z][A-Za-z0-9]*(=[A-Za-z0-9]+)?", feature), \
                    f"{table} gives {name} {feature!r}, which isn't a feature's name"
                base = feature.split("=")[0]
                assert [f.split("=")[0] for f in listed].count(base) == 1, \
                    f"{table} lists {base} for {name} more than once"
    for name in sorted(set(EXPERIMENTAL_FEATURES) & set(UPCOMING_FEATURES)):
        both = sorted(set(EXPERIMENTAL_FEATURES[name]) & set(UPCOMING_FEATURES[name]))
        assert not both, f"{name} lists {', '.join(both)} as both experimental and upcoming: a feature is one or the other"


def copts_attr(name):
    """The `copts` lines enabling target `name`'s language features in its swift_library, or nothing."""
    flag = {"experimental": "-enable-experimental-feature", "upcoming": "-enable-upcoming-feature"}
    features = language_features(name)
    if not features:
        return ""
    return (
        "    # Language features (EXPERIMENTAL_FEATURES, UPCOMING_FEATURES in scripts/modules.py).\n"
        "    copts = [\n" + "".join(f'        "{flag[kind]}",\n        "{feature}",\n' for kind, feature in features) + "    ],\n"
    )


def check():
    names = [m[0] for m in MODULES]
    # A plugin is a dependency like a module, but no list of modules below but EXAMPLE_MODULES may name one.
    plugins = macro_names()
    assert len(names + plugins) == len(set(names + plugins)), "duplicate module"
    for name in APPLE_ONLY_TESTS:
        assert name in dict(TEST_TARGETS), f"APPLE_ONLY_TESTS names unknown test target {name}"
    for name in SIMULATOR_TESTS:
        assert name in dict(TEST_TARGETS), f"SIMULATOR_TESTS names unknown test target {name}"
    for name, files in SIMULATOR_TEST_SOURCES.items():
        assert name in SIMULATOR_TESTS, f"SIMULATOR_TEST_SOURCES names {name}, which SIMULATOR_TESTS doesn't list"
        assert files and len(files) == len(set(files)), f"SIMULATOR_TEST_SOURCES lists no file, or one twice, for {name}"
        for file in files:
            assert os.path.isfile(os.path.join(ROOT, "Tests", name, file)), \
                f"SIMULATOR_TEST_SOURCES names Tests/{name}/{file}, which doesn't exist"
        assert not simulator_only(name), \
            f"{name} depends on an iOS module or a Bazel label, so it runs in the simulator alone already: leave it out of SIMULATOR_TESTS"
    for platform, _, table, minimum, os_name in apple_simulator_platforms():
        table_name = apple_simulator_table_name(platform)
        for name in table:
            assert name in dict(TEST_TARGETS), f"{table_name} names unknown test target {name}"
            assert not simulator_only(name), \
                f"{name} depends on an iOS module or a Bazel label, which {os_name} can't build: leave it out of {table_name}"
            assert not any(is_macro(d) for d in dict(TEST_TARGETS)[name]), \
                f"{name} tests a compiler plugin, which only the Mac's tests can load: leave it out of {table_name}"
        if not table:
            continue
        version = re.search(rf"\.{os_name}\(\.v(\d+)(?:_(\d+))?\)", PLATFORMS)
        assert version, f"{', '.join(table)} run on {os_name} ({table_name}), which PLATFORMS doesn't name"
        minimum_name = apple_simulator_minimum_name(platform)
        assert minimum == f"{version.group(1)}.{version.group(2) or 0}", \
            f"{minimum_name} is {minimum} but PLATFORMS names .{os_name}(.v{version.group(1)}): keep the two in step"
        assert all(os.path.isfile(os.path.join(ROOT, "tools", d, "BUILD.bazel")) for d in (platform, "apple_simulator")), (
            f"{', '.join(table)} run in the {os_name} simulator ({table_name}), which needs tools/{platform} (its "
            f"runner) and tools/apple_simulator (the runner's rule and the device build test) that --{platform} ships: "
            f"from the project template's checkout, ./template.py add <project> --{platform}")
    for name, variables in TEST_ENVIRONMENT.items():
        assert name in dict(TEST_TARGETS), f"TEST_ENVIRONMENT names unknown test target {name}"
        assert variables, f"TEST_ENVIRONMENT gives {name} no variables: list at least one, or leave {name} out"
        for variable in variables:
            assert re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", variable), \
                f"TEST_ENVIRONMENT gives {name} {variable!r}, which isn't an environment variable's name"
            assert variables.count(variable) == 1, f"TEST_ENVIRONMENT lists {variable} for {name} more than once"
    simulated = {name for _, _, table, _, _ in apple_simulator_platforms() for name in table}
    for name in LIVE_TESTS:
        assert name in dict(TEST_TARGETS), f"LIVE_TESTS names unknown test target {name}"
        assert LIVE_TESTS.count(name) == 1, f"LIVE_TESTS lists {name} more than once"
        assert name not in PERFORMANCE_TESTS, \
            f"{name} is a live test, whose speed depends on a service: leave it out of PERFORMANCE_TESTS"
        assert not simulator_test(name) and name not in simulated, \
            f"{name} is a live test, which only its swift_test runs: leave it out of the simulator tests"
    check_language_features(names)
    check_sdk_frameworks(names)
    hostable = set(WATCH_SIMULATOR_TESTS) | set(TVOS_SIMULATOR_TESTS) | set(VISIONOS_SIMULATOR_TESTS)
    for name in HOSTED_SIMULATOR_TESTS:
        assert name in hostable, (
            f"HOSTED_SIMULATOR_TESTS names {name}, which none of WATCH_SIMULATOR_TESTS, TVOS_SIMULATOR_TESTS and "
            "VISIONOS_SIMULATOR_TESTS lists: only watchOS, tvOS and visionOS simulator tests run hosted")
    tables = {platform: (table, minimum) for platform, _, table, minimum, _ in apple_simulator_platforms()}
    for name, minimums in SIMULATOR_TEST_MINIMUMS.items():
        for platform, version in minimums.items():
            assert platform in tables, \
                f"SIMULATOR_TEST_MINIMUMS gives {name} a minimum for {platform}, which isn't watchos, tvos or visionos"
            table, minimum = tables[platform]
            assert name in table, (
                f"SIMULATOR_TEST_MINIMUMS gives {name} a {platform} minimum, but "
                f"{apple_simulator_table_name(platform)} doesn't list it")
            assert os_version(version) and os_version(version) > os_version(minimum), (
                f"SIMULATOR_TEST_MINIMUMS gives {name} {version!r} for {platform}, which isn't a version above "
                f"{apple_simulator_minimum_name(platform)} ({minimum})")
    for platform, _, table, minimum, os_name in apple_simulator_platforms():
        if not any(name in HOSTED_SIMULATOR_TESTS for name in table):
            continue
        with open(os.path.join(ROOT, "tools", platform, "BUILD.bazel")) as file:
            host = re.search(r'name = "test_host",.*?minimum_os_version = "([^"]+)"', file.read(), re.S)
        assert host, (
            f"HOSTED_SIMULATOR_TESTS runs tests inside tools/{platform}:test_host, which tools/{platform}/BUILD.bazel "
            f"doesn't define: from the project template's checkout, ./template.py update <project>")
        assert host.group(1) == minimum, (
            f"tools/{platform}:test_host's minimum_os_version is {host.group(1)} but "
            f"{apple_simulator_minimum_name(platform)} is {minimum}: keep the two in step")
    # The Apple Watch app (the app type's --watchos), its extensions and its launch test build at
    # WATCHOS_MINIMUM.
    for directory, _, files in os.walk(os.path.join(ROOT, "Apps")):
        if "BUILD.bazel" not in files:
            continue
        with open(os.path.join(directory, "BUILD.bazel")) as file:
            text = file.read()
        for rule, name, version in re.findall(
                r'^(watchos_application|watchos_extension|watchos_unit_test)\(\n    name = "([^"]+)",.*?minimum_os_version = "([^"]+)"',
                text, re.S | re.M):
            package = os.path.relpath(directory, ROOT)
            assert version == WATCHOS_MINIMUM, (
                f"//{package}:{name}'s minimum_os_version is {version} but WATCHOS_MINIMUM is {WATCHOS_MINIMUM}: "
                "keep the two in step")
    # A watch target's code (a swift_library for watchOS) builds on no module iOS alone builds.
    for directory, _, files in os.walk(os.path.join(ROOT, "Apps")):
        if "BUILD.bazel" not in files:
            continue
        with open(os.path.join(directory, "BUILD.bazel")) as file:
            text = file.read()
        for library in re.findall(r"^swift_library\(\n.*?^\)", text, re.S | re.M):
            if '"@platforms//os:watchos"' not in library:
                continue
            package = os.path.relpath(directory, ROOT)
            name = re.search(r'name = "([^"]+)"', library).group(1)
            for module in re.findall(r'"//Sources/([^":]+)(?::[^"]*)?"', library):
                assert module not in IOS_MODULES or module in WATCH_MODULES, (
                    f"//{package}:{name} builds for watchOS but depends on {module}, which IOS_MODULES builds for "
                    f"iOS alone: add {module} to WATCH_MODULES to build it for watchOS too")
    platform_tests = sorted({name for _, _, table, _, _ in apple_simulator_platforms() for name in table})
    if platform_tests:
        with open(os.path.join(ROOT, ".bazelrc")) as file:
            assert "--local_resources=simulator=" in file.read(), (
                f"{', '.join(platform_tests)} run in the watchOS, tvOS or visionOS simulator, one at a time through "
                ".bazelrc's --local_resources=simulator=1, which --watchos, --tvos and --visionos ship")
    simulator_tests = sorted(name for name, _ in TEST_TARGETS if simulator_test(name))
    if simulator_tests:
        with open(os.path.join(ROOT, ".bazelrc")) as file:
            settings = "--local_resources=simulator=" in file.read()
        assert os.path.isfile(os.path.join(ROOT, "tools", "test_host", "BUILD.bazel")) and settings, (
            f"{', '.join(simulator_tests)} run in the iOS simulator (SIMULATOR_TESTS, or a dependency on an iOS "
            "module or a Bazel label), which needs the test host (tools/test_host) and the simulator settings "
            "in .bazelrc (--ios_minimum_os, --ios_simulator_device, --ios_simulator_version, "
            "--local_resources=simulator=1) that the app type, --ios and --simulator ship: from the project "
            "template's checkout, ./template.py add <project> --simulator (or --ios, for an iOS app too)")
    packages = [p[0] for p in PACKAGES]
    for name, _, version in PACKAGES:
        if version.startswith("range:"):
            lower, upper = version_range(version)
            assert "..<" in version and semantic_version(lower) and semantic_version(upper), (
                f"PACKAGES gives {name} {version!r}: write a range as range:<lower>..<<upper>, two versions "
                "such as range:603.0.0..<605.0.0")
            assert semantic_version(lower) < semantic_version(upper), \
                f"PACKAGES gives {name} {version!r}, whose lower bound isn't below its upper"
        # A bare minimum is `from:`, which takes every later 0.x minor release, and those may break the API.
        assert ":" in version or not version.startswith("0."), (
            f"PACKAGES gives {name} {version!r}, a 0.x release whose minor releases may break its API: "
            f"write \"minor:{version}\" for its patch releases, or exact:/range: to say otherwise")
    repeated = sorted({name for name in packages if packages.count(name) > 1})
    assert not repeated, (f"PACKAGES lists {', '.join(repeated)} more than once (a template update can add a row beside "
                          "the project's own): keep one")
    for name, traits in PACKAGE_TRAITS.items():
        assert name in packages, f"PACKAGE_TRAITS names unknown package {name}"
        assert isinstance(traits, list), f"PACKAGE_TRAITS gives {name} {traits!r}, not a list of traits"
        assert len(traits) == len(set(traits)), f"PACKAGE_TRAITS lists a trait of {name} more than once"
    for name, deps in [(m[0], m[3]) for m in MODULES + MACROS] + [(e[0], e[2]) for e in EXECUTABLES]:
        for d in deps:
            if "/" in d:
                assert d.split("/")[0] in packages, f"{name} depends on unknown package {d}"
            else:
                assert d in names + plugins, f"{name} depends on unknown {d}"
    for name, _, _, deps in MACROS:
        for d in deps:
            if "/" in d:
                continue
            assert not is_macro(d), f"the plugin {name} depends on the plugin {d}: share the code through a module in MODULES"
            assert d not in IOS_MODULES, f"the plugin {name} depends on the iOS module {d}, which the compiler can't load"
            assert d not in TESTING_MODULES, f"the plugin {name} depends on {d}, which imports Testing, a test-only library"
            reached = plugins_reached(d)
            assert not reached, (f"the plugin {name} depends on {d}, which reaches the plugin {reached[0]}: a plugin's "
                                 "modules run inside the compiler and use no macros")
            assert d not in EXAMPLE_MODULES or name in EXAMPLE_MODULES, \
                f"the plugin {name} depends on the example module {d}, so it must be in EXAMPLE_MODULES"
    executables = [e[0] for e in EXECUTABLES]
    assert not set(executables) & set(names + plugins + [PROJECT]), "an executable shares a module's name"
    tests = [t[0] for t in TEST_TARGETS]
    assert len(tests) == len(set(tests)), "duplicate test target"
    for name, deps in TEST_TARGETS:
        for d in deps:
            if d.startswith("//"):
                continue
            if "/" in d:
                assert d.split("/")[0] in packages, f"{name} depends on unknown package {d}"
            else:
                assert d in names + plugins + [PROJECT, TEST_SUPPORT], f"{name} depends on unknown {d}"
        assert not (simulator_test(name) and any(is_macro(d) for d in deps)), \
            f"{name} tests a compiler plugin, which only tests on the Mac can link"
    # A command plugin shares SwiftPM's namespace of targets and products.
    taken = {**{t: "a test target" for t in tests + [TEST_SUPPORT]}, **{e: "an executable" for e in executables},
             **{m: "a macro" for m in plugins}, **{m: "a module" for m in names + [PROJECT]}}
    commands = [p[0] for p in PLUGINS]
    assert len(commands) == len(set(commands)), "duplicate command plugin"
    verbs = [p[1] for p in PLUGINS]
    assert len(verbs) == len(set(verbs)), "two command plugins share a verb"
    for name, _, _, _ in PLUGINS:
        assert name not in taken, f"the command plugin {name} has the name of {taken.get(name)}"
        assert glob.glob(os.path.join(ROOT, "Plugins", name, "**", "*.swift"), recursive=True), \
            f"the command plugin {name} has no Swift sources in Plugins/{name}"
    assert not PLUGINS, ("PLUGINS lists command plugins, which are SwiftPM's (`swift package <verb>`), and this "
                         "project has no SwiftPM (--no-swiftpm): Bazel builds none of them")
    for name in PERFORMANCE_TESTS:
        assert name in tests, f"PERFORMANCE_TESTS names unknown test target {name}"
        # A SIMULATOR_TESTS target takes only its debug tests into the simulator (test_build_bazel);
        # a simulator-only one has no Mac runner for its Performance/ tests to stay on.
        assert not simulator_only(name), f"{name} runs in the simulator alone, which PERFORMANCE_TESTS doesn't support"
    for name in IOS_MODULES:
        assert name in names, f"IOS_MODULES names unknown module {name}"
    for name in EXAMPLE_MODULES:
        assert name in names + plugins, f"EXAMPLE_MODULES names unknown module {name}"
    for name in NON_UMBRELLA_MODULES:
        assert name in names, f"NON_UMBRELLA_MODULES names unknown module {name}"
        assert name != PROJECT and umbrella(), f"NON_UMBRELLA_MODULES lists {name}, but the package has no umbrella to leave it out of"
        assert name not in EXAMPLE_MODULES, f"{name} is an example module, which the umbrella already leaves out"
        assert name not in IOS_MODULES, f"{name} is an iOS module, which the umbrella already leaves out"
    for name, _, _, deps in MODULES:
        if name not in EXAMPLE_MODULES:
            for d in deps:
                assert d not in EXAMPLE_MODULES, f"{name} depends on the example module {d}, so it must be in EXAMPLE_MODULES"
    for name, _, _, deps in MODULES:
        if name not in IOS_MODULES:
            for d in deps:
                assert d not in IOS_MODULES, f"{name} depends on the iOS module {d}, so it must be in IOS_MODULES"
    for name in WATCH_MODULES:
        assert name in IOS_MODULES, f"WATCH_MODULES names {name}, which isn't in IOS_MODULES"
        for d in dict((m[0], m[3]) for m in MODULES)[name]:
            assert d not in IOS_MODULES or d in WATCH_MODULES, \
                f"{name} is in WATCH_MODULES and depends on the iOS module {d}, so {d} must be in WATCH_MODULES too"
    for name in TESTING_MODULES:
        assert name in names or (name == PROJECT and umbrella()), f"TESTING_MODULES names unknown module {name}"
        assert name not in IOS_MODULES, f"{name} is an iOS module, which the app ships, so it can't import Testing"
        assert not umbrella() or PROJECT in TESTING_MODULES or name in NON_UMBRELLA_MODULES + EXAMPLE_MODULES, (
            f"{name} imports Testing, so the umbrella must leave it out: list it in NON_UMBRELLA_MODULES (or, in a "
            f"package adopters import from test targets alone, list {PROJECT} in TESTING_MODULES too)")
    for name, _, _, deps in MODULES:
        if name not in TESTING_MODULES:
            for d in deps:
                assert d not in TESTING_MODULES, f"{name} depends on {d}, which imports Testing, so it must be in TESTING_MODULES"
    for name, _, deps in EXECUTABLES:
        for d in deps:
            assert d not in TESTING_MODULES, f"the executable {name} depends on {d}, which imports Testing, a test-only library"
    for name, launched in TEST_EXECUTABLES.items():
        assert name in tests, f"TEST_EXECUTABLES names unknown test target {name}"
        assert not simulator_only(name), f"{name} runs in the simulator alone, which can't start {', '.join(launched)}"
        for e in launched:
            assert e in executables, f"TEST_EXECUTABLES gives {name} the unknown executable {e}"
    for name in SOURCE_READING_TESTS:
        assert name in tests, f"SOURCE_READING_TESTS names unknown test target {name}"
        assert SOURCE_READING_TESTS.count(name) == 1, f"SOURCE_READING_TESTS lists {name} more than once"
        assert not simulator_only(name), f"{name} runs in the simulator alone, which can't read the repository's sources"
    check_resources(names)
    check_generated_sources(names, tests)


def macro_names():
    """The compiler plugins' names (MACROS)."""
    return [m[0] for m in MACROS]


def plugins_reached(name):
    """The compiler plugins module `name` depends on, directly or through other modules, sorted."""
    deps = {m[0]: m[3] for m in MODULES}
    reached, seen, pending = set(), set(), [name]
    while pending:
        d = pending.pop()
        if d in seen or "/" in d:
            continue
        seen.add(d)
        if is_macro(d):
            reached.add(d)
        else:
            pending += deps.get(d, [])
    return sorted(reached)


def is_macro(d):
    """Whether dependency `d` names a compiler plugin (MACROS)."""
    return d in macro_names()


def simulator_only(name):
    """Whether test target `name` runs in the iOS simulator alone: it depends on an iOS module or a Bazel
    label."""
    deps = dict(TEST_TARGETS)[name]
    return any(d in IOS_MODULES or d.startswith("//") for d in deps)


def simulator_test(name):
    """Whether test target `name` runs in the iOS simulator: alone, or on the Mac too (SIMULATOR_TESTS)."""
    return name in SIMULATOR_TESTS or simulator_only(name)


def simulator_label(name):
    """The ios_unit_test that runs simulator test target `name`: the package's own target, or
    `<name>Simulator` beside the Mac tests for one in SIMULATOR_TESTS."""
    return f"//Tests/{name}" + (f":{name}Simulator" if name in SIMULATOR_TESTS else "")


def apple_simulator_platforms():
    """The platforms whose simulator tests tools/apple_simulator runs: (platform as Bazel names it, the
    stem of its targets' names, its table, its deployment target, its name in PLATFORMS)."""
    return [
        ("watchos", "Watch", WATCH_SIMULATOR_TESTS, WATCHOS_MINIMUM, "watchOS"),
        ("tvos", "TV", TVOS_SIMULATOR_TESTS, TVOS_MINIMUM, "tvOS"),
        ("visionos", "Vision", VISIONOS_SIMULATOR_TESTS, VISIONOS_MINIMUM, "visionOS"),
    ]


def apple_simulator_table_name(platform):
    """The table that lists `platform`'s simulator tests, for messages."""
    return {"watchos": "WATCH_SIMULATOR_TESTS", "tvos": "TVOS_SIMULATOR_TESTS", "visionos": "VISIONOS_SIMULATOR_TESTS"}[platform]


def apple_simulator_minimum_name(platform):
    """The constant that holds `platform`'s deployment target, for messages."""
    return {"watchos": "WATCHOS_MINIMUM", "tvos": "TVOS_MINIMUM", "visionos": "VISIONOS_MINIMUM"}[platform]


def simulator_labels(name):
    """Every simulator test that runs test target `name`: its ios_unit_test (simulator_label) when it
    runs in the iOS simulator, and `<name><Stem>Simulator` for each of WATCH_SIMULATOR_TESTS,
    TVOS_SIMULATOR_TESTS and VISIONOS_SIMULATOR_TESTS that lists it."""
    return ([simulator_label(name)] if simulator_test(name) else []) \
        + [f"//Tests/{name}:{name}{stem}Simulator" for _, stem, table, _, _ in apple_simulator_platforms() if name in table]


def requirement(version):
    """A package's version requirement in a manifest: `from:` the minimum, `exact:` a pinned release,
    `.upToNextMinor(from:)` for `minor:`, patch releases only, or a half-open range
    (`"603.0.0"..<"605.0.0"`) for `range:603.0.0..<605.0.0`. check() refuses a malformed range."""
    if version.startswith("exact:"):
        return f'exact: "{version.removeprefix("exact:")}"'
    if version.startswith("minor:"):
        return f'.upToNextMinor(from: "{version.removeprefix("minor:")}")'
    if version.startswith("range:"):
        lower, upper = version_range(version)
        return f'"{lower}"..<"{upper}"'
    return f'from: "{version}"'


def package_declaration(package):
    """The `.package(...)` that declares `package`, a row of PACKAGES, in a manifest, with the traits
    PACKAGE_TRAITS gives it."""
    identity, url, version = package
    traits = PACKAGE_TRAITS.get(identity)
    traits_argument = "" if traits is None else f", traits: [{', '.join(swift_string(t) for t in traits)}]"
    return f'.package(url: "{url}", {requirement(version)}{traits_argument})'


def version_range(version):
    """The (lower, upper) bounds of a `range:<lower>..<<upper>` version, as written."""
    lower, _, upper = version.removeprefix("range:").partition("..<")
    return lower, upper


def semantic_version(text):
    """`text`'s (major, minor, patch) when it is a semantic version (a pre-release or build suffix
    allowed), else None."""
    match = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?", text)
    return tuple(int(part) for part in match.groups()) if match else None


def os_version(text):
    """`text`'s components when it is an operating system version such as "26.0", else None."""
    return tuple(int(part) for part in text.split(".")) if re.fullmatch(r"\d+(?:\.\d+){0,2}", text) else None


def umbrella_import(name):
    """The umbrella's import of module `name`, left out on the platforms whose build leaves the module
    out (the NON_<PLATFORM>_TARGETS tables)."""
    platforms = []
    if platforms:
        return f"#if {' && '.join(f'!os({p})' for p in platforms)}\n@_exported import {name}\n#endif\n"
    return f"@_exported import {name}\n"


def umbrella():
    """Whether the package has a generated umbrella module: unless MODULES lists the project's name."""
    return PROJECT not in [m[0] for m in MODULES]


def package_modules():
    """MODULES every platform builds: every one but the iOS modules."""
    return [m for m in MODULES if m[0] not in IOS_MODULES]


def library_modules():
    """MODULES the umbrella may import: every one package_modules() lists but the example modules."""
    return [m for m in package_modules() if m[0] not in EXAMPLE_MODULES]


def umbrella_modules():
    """MODULES the generated umbrella imports: every library product but NON_UMBRELLA_MODULES."""
    return [m for m in library_modules() if m[0] not in NON_UMBRELLA_MODULES]


def apple_only(d):
    return "/" in d and d.split("/")[0] in APPLE_ONLY_PACKAGES


def bazel_deps(deps, testing=False, ios=False):
    """A `deps` attribute, or nothing when there are none; Apple-only products sit in a macOS `select`,
    but for a target only iOS builds (`ios`), which lists them with the rest.
    A compiler plugin (MACROS) goes in a `plugins` attribute instead, but for a test library
    (`testing`), which links the plugin's `<name>Library` in its own package (see MACROS)."""
    if testing:
        return _bazel_deps([f":{d}Library" if is_macro(d) else d for d in deps], ios)
    plugins = "".join(f'        "{bazel_label(d)}",\n' for d in deps if is_macro(d))
    return _bazel_deps([d for d in deps if not is_macro(d)]) + (f"    plugins = [\n{plugins}    ],\n" if plugins else "")


# The Apple operating systems Bazel's platforms name, for APPLE_ONLY_PACKAGES' select.
APPLE_OSES = ["macos", "ios", "tvos", "watchos", "visionos"]


def _bazel_deps(deps, ios=False):
    if not deps:
        return ""
    listed = "".join(f'        "{bazel_label(d)}",\n' for d in deps if ios or not apple_only(d))
    text = f"    deps = [\n{listed}    ]"
    apple = "".join(f'            "{bazel_label(d)}",\n' for d in deps if not ios and apple_only(d))
    if apple:
        # Every Apple OS: a module built for the simulator (an iOS
        # module's dependency, a SIMULATOR_TESTS target) would otherwise compile out, without an
        # error, the code it holds under `#if canImport` of these products.
        keys = "".join(f'        "@platforms//os:{os_name}": [\n{apple}        ],\n' for os_name in APPLE_OSES)
        text += (
            " + select({\n"
            "        # Apple-only packages (APPLE_ONLY_PACKAGES in scripts/modules.py).\n"
            f"{keys}"
            '        "//conditions:default": [],\n'
            "    })"
        )
    return text + ",\n"


def bazel_label(d):
    if d.startswith("//") or d.startswith(":"):
        return d
    if "/" in d:
        package, product = d.split("/")
        return f"@swiftpkg_{package.replace('-', '_')}//:{product}"
    if d == TEST_SUPPORT:
        return f"//Tests/{TEST_SUPPORT}"
    return f"//Sources/{d}"


def resources_bazel(name):
    """Target `name`'s resources in its BUILD.bazel (RESOURCES): the load, the swift_library's `srcs`
    and `data`, and the module_resources call (tools/resources.bzl). Without resources, the plain
    `srcs` and nothing else."""
    entries = RESOURCES.get(name, [])
    if not entries:
        return "", f"    srcs = {swift_srcs(name)},\n", "", ""
    what = ("speed-reliant tests' fixtures" if performance_parent(name)
            else "tests' fixtures" if resources_directory(name).startswith("Tests/") else "module's resources")
    target = resources_target(name)
    # The speed-reliant target's SwiftPM path is the package's Performance/, which its entries are
    # relative to.
    directory = '    directory = "Performance",\n' if performance_parent(name) else ""
    lists = "".join(
        f"    {rule} = [\n" + "".join(f'        "{path}",\n' for r, path in entries if r == rule) + "    ],\n"
        for rule in ("process", "copy") if any(r == rule for r, _ in entries)
    )
    return (
        'load("//tools:resources.bzl", "module_resources", "module_resources_data")\n',
        '    # `Bundle.module`, as SwiftPM generates it, for the resources below.\n'
        f'    srcs = {swift_srcs(name)} + [":{target}Accessor"],\n',
        f'    data = module_resources_data("{target}"),\n',
        f"\n# The {what} (RESOURCES in scripts/modules.py), in the bundle SwiftPM builds for them.\n"
        "module_resources(\n"
        f'    name = "{target}",\n'
        f'    bundle_name = "{PROJECT}_{name}",\n'
        f'    bundle_id = "{PROJECT.lower()}.{name}.resources",\n'
        f"{directory}"
        f"{lists}"
        ")\n",
    )


def dependency_manifest():
    deps = "".join(f"        {package_declaration(p)},\n" for p in PACKAGES)
    return (
        f"// swift-tools-version: {SWIFT}\n"
        "import PackageDescription\n\n"
        "// GENERATED by scripts/modules.py. Dependency-resolution manifest for Bazel\n"
        "// (rules_swift_package_manager), from PACKAGES in scripts/modules.py.\n"
        "// After changing it, run `just resolve`.\n"
        "let package = Package(\n"
        f'    name: "{PROJECT}Dependencies",\n'
        f'    platforms: [.macOS("{MACOS_MINIMUM}")],\n'
        f"    dependencies: [\n{deps}    ]\n"
        ")\n"
    )


def build_bazel(name, description, deps, linked=()):
    """A module's BUILD.bazel. `linked` names modules its catalog links to without importing them:
    their archives join its docs' dependencies alone."""
    resources_load, srcs_attr, data_attr, resources = resources_bazel(name)
    generated_load, generated = generated_bazel(name)
    deps_attr = bazel_deps(deps)
    linkopts = linkopts_attr(name)
    defines_attr = (
        "    # Mock<Protocol> types from @Mockable, in debug builds only (MOCKING in scripts/modules.py).\n"
        '    defines = select({"//tools:debug": ["MOCKING"], "//conditions:default": []}),\n'
    ) if MOCKING in deps else ""
    copts = copts_attr(name)
    testing_attr = (
        "    # Imports Testing, found on the developer search paths (TESTING_MODULES in scripts/modules.py).\n"
        "    always_include_developer_search_paths = True,\n"
    ) if name in TESTING_MODULES else ""
    # The iOS module's BUILD.bazel below, built for watchOS as well. Written out whole rather than
    # patched, so a project without the watch app keeps the iOS text as it is.
    if name in WATCH_MODULES:
        return (
            "# GENERATED by scripts/modules.py — edit the table there, then run `just modules`.\n\n"
            f"{resources_load}"
            'load("//tools:swift_rules.bzl", "swift_library")\n\n'
            f"# {description}\n"
            "# iOS and watchOS only (IOS_MODULES and WATCH_MODULES in scripts/modules.py): built through the\n"
            "# iPhone and watch apps and the simulator tests, skipped by `bazel build //...` on the Mac.\n"
            "swift_library(\n"
            f'    name = "{name}",\n'
            f"{srcs_attr}"
            f"{data_attr}"
            f'    module_name = "{name}",\n'
            f"{defines_attr}"
            f"{copts}"
            f"{deps_attr}"
            "    target_compatible_with = select({\n"
            '        "@platforms//os:ios": [],\n'
            '        "@platforms//os:watchos": [],\n'
            '        "//conditions:default": ["@platforms//:incompatible"],\n'
            "    }),\n"
            '    visibility = ["//visibility:public"],\n'
            ")\n"
            f"{resources}"
        )
    if name in IOS_MODULES:
        return (
            "# GENERATED by scripts/modules.py — edit the table there, then run `just modules`.\n\n"
            f"{resources_load}"
            'load("//tools:swift_rules.bzl", "swift_library")\n\n'
            f"# {description}\n"
            "# iOS only (IOS_MODULES in scripts/modules.py): built for the simulator through the app and the\n"
            "# simulator tests, skipped by `bazel build //...` on the Mac.\n"
            "swift_library(\n"
            f'    name = "{name}",\n'
            f"{srcs_attr}"
            f"{data_attr}"
            f'    module_name = "{name}",\n'
            f"{defines_attr}"
            f"{copts}"
            f"{deps_attr}"
            '    target_compatible_with = ["@platforms//os:ios"],\n'
            '    visibility = ["//visibility:public"],\n'
            ")\n"
            f"{resources}"
        )
    if name in EXAMPLE_MODULES:
        return (
            "# GENERATED by scripts/modules.py — edit the table there, then run `just modules`.\n\n"
            f"{generated_load}"
            f"{resources_load}"
            'load("//tools:swift_rules.bzl", "swift_library")\n\n'
            f"{generated}"
            f"# {description}\n"
            "# An example (EXAMPLE_MODULES in scripts/modules.py): no product, umbrella import or docs.\n"
            "swift_library(\n"
            f'    name = "{name}",\n'
            f"{srcs_attr}"
            f"{data_attr}"
            f'    module_name = "{name}",\n'
            f"{defines_attr}"
            f"{copts}"
            f"{deps_attr}"
            f"{testing_attr}"
            '    visibility = ["//visibility:public"],\n'
            ")\n"
            f"{resources}"
        )
    doc_deps = "".join(f'        "{bazel_label(d)}:{d}Documentation",\n' for d in [*deps, *linked] if "/" not in d and not is_macro(d))
    doc_deps_attr = f"    deps = [\n{doc_deps}    ],\n" if doc_deps else ""
    docs_testing_attr = "    always_include_developer_search_paths = True,\n" if name in TESTING_MODULES else ""
    return (
        "# GENERATED by scripts/modules.py — edit the table there, then run `just modules`.\n\n"
        'load("//tools:docc.bzl", "docc_archive")\n'
        f"{generated_load}"
        f"{resources_load}"
        'load("//tools:swift_rules.bzl", "swift_library")\n\n'
        f"{generated}"
        f"# {description}\n"
        "swift_library(\n"
        f'    name = "{name}",\n'
        f"{srcs_attr}"
        f"{data_attr}"
        f'    module_name = "{name}",\n'
        f"{defines_attr}"
        f"{copts}"
        f"{linkopts}"
        f"{deps_attr}"
        f"{testing_attr}"
        '    visibility = ["//visibility:public"],\n'
        ")\n"
        f"{resources}"
        "\n"
        "# The module's DocC archive, merged into //:docs. `manual` keeps it out of `bazel build //...`.\n"
        "docc_archive(\n"
        f'    name = "{name}Documentation",\n'
        f'    module = ":{name}",\n'
        '    catalog = glob(["*.docc/**"], allow_empty = True),\n'
        f"{doc_deps_attr}"
        f"{docs_testing_attr}"
        '    tags = ["manual"],\n'
        '    visibility = ["//visibility:public"],\n'
        ")\n"
    )


def executable_build_bazel(name, description, deps):
    deps_attr = bazel_deps(deps)
    return (
        "# GENERATED by scripts/modules.py — edit EXECUTABLES there, then run `just modules`.\n\n"
        'load("//tools:swift_rules.bzl", "swift_binary")\n\n'
        f"# {description}\n"
        "swift_binary(\n"
        f'    name = "{name}",\n'
        '    srcs = glob(["**/*.swift"], exclude = ["*.docc/**"]),\n'
        f'    module_name = "{name}",\n'
        f"{deps_attr}"
        '    visibility = ["//visibility:public"],\n'
        ")\n"
    )


def macro_build_bazel(name, description, deps):
    return (
        "# GENERATED by scripts/modules.py — edit MACROS there, then run `just modules`.\n\n"
        'load("//tools:swift_rules.bzl", "swift_compiler_plugin")\n\n'
        f"# {description}\n"
        "swift_compiler_plugin(\n"
        f'    name = "{name}",\n'
        '    srcs = [":srcs"],\n'
        f'    module_name = "{name}",\n'
        f"{bazel_deps(deps)}"
        '    visibility = ["//visibility:public"],\n'
        ")\n\n"
        "# The sources, which the plugin's tests also compile as a library (MACROS in scripts/modules.py).\n"
        "filegroup(\n"
        '    name = "srcs",\n'
        '    srcs = glob(["**/*.swift"], exclude = ["*.docc/**"]),\n'
        '    visibility = ["//Tests:__subpackages__"],\n'
        ")\n"
    )


def macro_library_bazel(name):
    """The testonly library of plugin `name`'s sources that a test package links (see MACROS)."""
    deps = dict((m[0], m[3]) for m in MACROS)[name]
    return (
        f"# {name}'s sources as a library of the same module, for these tests to link (MACROS in\n"
        "# scripts/modules.py). Its `@main` entry point is renamed, as swift_compiler_plugin renames\n"
        "# the plugin's, so it doesn't clash with the test runner's.\n"
        "swift_library(\n"
        f'    name = "{name}Library",\n'
        "    testonly = True,\n"
        f'    srcs = ["//Sources/{name}:srcs"],\n'
        f'    module_name = "{name}",\n'
        "    copts = [\n"
        '        "-Xfrontend",\n'
        '        "-entry-point-function-name",\n'
        '        "-Xfrontend",\n'
        f'        "{name}_main",\n'
        "    ],\n"
        f'    tags = ["{RELEASE_EXCLUDED_TAG}"],\n'
        f"{bazel_deps(deps)}"
        ")\n\n"
    )


def macros_bzl():
    packages = "".join(f'    "Sources/{name}",\n' for name in macro_names())
    return (
        '"""GENERATED by scripts/modules.py (MACROS) — edit the table there, then run `just modules`."""\n\n'
        "# The source packages that hold a compiler plugin rather than a library: the root BUILD.bazel\n"
        "# leaves them out of the docs and the products.\n"
        f"MACRO_PACKAGES = [\n{packages}]\n"
    )


def test_support_build_bazel():
    deps_attr = bazel_deps(TEST_SUPPORT_DEPENDENCIES)
    generated_load, generated = generated_bazel(TEST_SUPPORT)
    return (
        "# GENERATED by scripts/modules.py — edit TEST_SUPPORT_DEPENDENCIES there, then run `just modules`.\n\n"
        f"{generated_load}"
        'load("//tools:swift_rules.bzl", "swift_library")\n\n'
        f"{generated}"
        "# Shared fixtures for every test target: data and generators only, no assertion helpers.\n"
        "swift_library(\n"
        f'    name = "{TEST_SUPPORT}",\n'
        "    testonly = True,\n"
        f"    srcs = {swift_srcs(TEST_SUPPORT)},\n"
        f'    module_name = "{TEST_SUPPORT}",\n'
        f"{deps_attr}"
        '    visibility = ["//visibility:public"],\n'
        ")\n"
    )


def env_inherit_attr(name):
    """The `env_inherit` line for test target `name`'s runners (TEST_ENVIRONMENT), or nothing."""
    variables = TEST_ENVIRONMENT.get(name)
    if not variables:
        return ""
    return "    env_inherit = [" + ", ".join(f'"{v}"' for v in variables) + "],\n"


def sources_bazel():
    """The `srcs` filegroup a module's or executable's BUILD.bazel ends with, its Swift files and
    DocC pages for the tests that read them (SOURCE_READING_TESTS), or nothing when no test does. A
    compiler plugin's BUILD.bazel has one already (macro_build_bazel), of Swift files alone, since
    the plugin compiles it."""
    if not SOURCE_READING_TESTS:
        return ""
    return (
        "\n# The Swift files and DocC pages, which tests read as data (SOURCE_READING_TESTS in scripts/modules.py).\n"
        "filegroup(\n"
        '    name = "srcs",\n'
        '    srcs = glob(["**/*.swift"], exclude = ["*.docc/**"]) + glob(["*.docc/**/*.md"], allow_empty = True),\n'
        '    visibility = ["//Tests:__subpackages__"],\n'
        ")\n"
    )


def test_sources_bazel():
    """The `srcs` filegroup a test target's or the test-support module's BUILD.bazel ends with, every
    Swift file under it for the tests that read them (SOURCE_READING_TESTS), or nothing when no test
    does. Its Performance/ and Generated/ files are in the same package, so it holds them too."""
    if not SOURCE_READING_TESTS:
        return ""
    return (
        "\n# The Swift files, which tests read as data (SOURCE_READING_TESTS in scripts/modules.py).\n"
        "filegroup(\n"
        '    name = "srcs",\n'
        '    srcs = glob(["**/*.swift"]),\n'
        '    visibility = ["//Tests:__subpackages__"],\n'
        ")\n"
    )


def runfiles_attrs(name):
    """The `data` and `env` lines that hand test target `name`'s swift_test what it reads or runs: the
    executables it starts (TEST_EXECUTABLES), each found through a variable of its name, and the
    repository's own sources (SOURCE_READING_TESTS). Nothing for a target that needs neither."""
    executables = TEST_EXECUTABLES.get(name, [])
    data = [f'"//Sources/{e}"' for e in executables]
    data_attr = f"    data = [{', '.join(data)}],\n" if data else ""
    if name in SOURCE_READING_TESTS:
        data += ['"//:MODULE.bazel"']
        data += [f'"//Sources/{source}:srcs"' for source in source_directories()]
        data += [f'"//Tests/{test}:srcs"' for test in test_directories()]
        data_attr = "    data = [\n" + "".join(f"        {label},\n" for label in data) + "    ],\n"
    env = "".join(f'        "{e}": "$(rootpath //Sources/{e})",\n' for e in executables)
    return data_attr + (f"    env = {{\n{env}    }},\n" if executables else "")


def source_directories():
    """The directories under Sources/ that hold a target of these tables: modules, compiler plugins,
    executables and the generated umbrella."""
    return [m[0] for m in MODULES + MACROS] + [e[0] for e in EXECUTABLES] + ([PROJECT] if umbrella() else [])


def test_directories():
    """The directories under Tests/ that hold a target of these tables: test targets, the simulator's
    included, and the test-support module."""
    return [t[0] for t in TEST_TARGETS] + [TEST_SUPPORT]


def test_targets_bazel(name, deps, size, srcs, tags, simulator=False, environment=None, platforms=()):
    """One test module: its library, the swift_test that `bazel test` runs, and the Xcode bundle; with
    `simulator`, the ios_unit_test that runs the same library in the simulator too (SIMULATOR_TESTS);
    for each of `platforms` (apple_simulator_platforms), its unit test and the device build of it.
    `environment` names the TEST_ENVIRONMENT entry its runners inherit, `name` by default."""
    env_attr = env_inherit_attr(environment or name)
    # `bazel test` runs in a copy of the root; Xcode has to be sent there (tools/run_from_workspace.c).
    run_from_workspace = ', "//tools:run_from_workspace"' if name in SOURCE_READING_TESTS else ""
    tags_attr = f"    tags = {tags},\n".replace("'", '"') if tags else ""
    # A live test's runner alone carries LIVE_TEST_TAGS: its library still builds with `//...`.
    test_tags = tags + (LIVE_TEST_TAGS if name in LIVE_TESTS else [])
    test_tags_attr = f"    tags = {test_tags},\n".replace("'", '"') if test_tags else ""
    # SnapshotTesting finds a reference beside the test file through #filePath, which Bazel makes
    # relative to the workspace, and a test runs from its runfiles: so the references go in them.
    # A test target's fixtures (RESOURCES) are a bundle of their own, found by `Bundle.module`.
    resources = bool(RESOURCES.get(name))
    srcs += f' + [":{resources_target(name)}Accessor"]' if resources else ""
    data = (['glob(["__Snapshots__/**"], allow_empty = True)'] if SNAPSHOT_TESTING in deps else []) \
        + ([f'module_resources_data("{resources_target(name)}")'] if resources else [])
    data_attr = f"    data = {' + '.join(data)},\n" if data else ""
    compatible_attr = ('    target_compatible_with = select({\n'
                       '        # APPLE_ONLY_TESTS in scripts/modules.py: nothing to run elsewhere.\n'
                       '        "@platforms//os:macos": [],\n'
                       '        "//conditions:default": ["@platforms//:incompatible"],\n'
                       '    }),\n'
                       if name in APPLE_ONLY_TESTS else "")
    return (
        "swift_library(\n"
        f'    name = "{name}Library",\n'
        "    testonly = True,\n"
        "    # Tests are found through metadata the linker would otherwise drop, since nothing\n"
        "    # references them by name.\n"
        "    alwayslink = True,\n"
        f"    srcs = {srcs},\n"
        f"{data_attr}"
        f'    module_name = "{name}",\n'
        f"{copts_attr(name)}"
        f"{tags_attr}"
        f"{bazel_deps(deps, testing=True)}"
        ")\n\n"
        "# `bazel test` / `just test`: a standalone executable, fast to start and run in Bazel's sandbox.\n"
        "swift_test(\n"
        f'    name = "{name}",\n'
        f"{env_attr}"
        f"{runfiles_attrs(name)}"
        f'    size = "{size}",\n'
        f"{test_tags_attr}"
        f"{compatible_attr}"
        f'    deps = [":{name}Library"],\n'
        ")\n\n"
        "# The generated Xcode project: a real .xctest bundle (an MH_BUNDLE), which is what Xcode's test\n"
        "# runner loads. `manual` keeps it out of `bazel test //...`; it runs through xcodebuild, so it\n"
        "# is only for Xcode. XCTest refuses exit tests in a sandboxed host, hence `no-sandbox`. The\n"
        "# runner leaves the result bundle as one archive, tests.xcresult.zip (tools/BUILD.bazel).\n"
        "macos_unit_test(\n"
        f'    name = "{name}Bundle",\n'
        f'    bundle_name = "{name}",\n'
        '    runner = "//tools:macos_test_runner",\n'
        f'    size = "{size}",\n'
        f'    minimum_os_version = "{MACOS_MINIMUM}",\n'
        '    tags = ["manual", "no-sandbox"],\n'
        "    # Visible so `//:xcodeproj` can name it as a top-level target.\n"
        '    visibility = ["//visibility:public"],\n'
        f'    deps = [":{name}Library"{run_from_workspace}],\n'
        ")\n"
    ) + (simulator_half_bazel(name, deps, srcs, tags, env_attr) if simulator else "") \
        + "".join(platform_half_bazel(name, deps, srcs, tags, env_attr, platform) for platform in platforms)


# The snapshot package, whose tests only the Mac runs.
SNAPSHOT_TESTING = "swift-snapshot-testing/SnapshotTesting"


def simulator_deps(deps):
    """A test target's `deps` for its simulator halves: all but SnapshotTesting. Snapshot tests are the
    Mac's (`#if os(macOS)`), so no simulator test uses it, and its 1.19.7 doesn't build for visionOS
    (Sources/SnapshotTesting/AssertSnapshot.swift:646 names `Image`, which Common/Internal.swift
    declares for macOS, iOS, tvOS and watchOS alone)."""
    return [d for d in deps if d != SNAPSHOT_TESTING]


def platform_half_bazel(name, deps, srcs, tags, env_attr, platform):
    """The same tests as test target `name`'s library, built for `platform`, one of
    apple_simulator_platforms (WATCH_SIMULATOR_TESTS, TVOS_SIMULATOR_TESTS, VISIONOS_SIMULATOR_TESTS):
    a library of their own, with its fixtures' bundle (RESOURCES) as the iOS simulator half's; the
    unit test that runs it in the simulator; and the build of that bundle for devices."""
    bazel_name, stem, _, minimum, os_name = platform
    minimum = SIMULATOR_TEST_MINIMUMS.get(name, {}).get(bazel_name, minimum)
    table_name = apple_simulator_table_name(bazel_name)
    hosted = name in HOSTED_SIMULATOR_TESTS
    # A hosted bundle needs a provisioning profile to build for a device, so the device build links
    # this hostless copy instead.
    device_bundle = (
        f"\n# The bundle without its host, which only the device build below builds: a hosted bundle needs a\n"
        "# provisioning profile to build for a device. `manual`, so nothing else builds it.\n"
        f"{bazel_name}_unit_test(\n"
        f'    name = "{name}{stem}DeviceBundle",\n'
        f'    minimum_os_version = "{minimum}",\n'
        '    tags = ["manual"],\n'
        f'    target_compatible_with = ["@platforms//os:{bazel_name}"],\n'
        f'    deps = [":{name}{stem}Library"],\n'
        ")\n"
    ) if hosted else ""
    tags_attr = f"    tags = {tags},\n".replace("'", '"') if tags else ""
    data_attr = '    data = module_resources_data("Resources"),\n' if RESOURCES.get(name) else ""
    return (
        f"\n# The same tests on {os_name} ({table_name} in scripts/modules.py), where the code under\n"
        f"# `#if os({os_name})` compiles. {os_name} only, so `bazel build //...` builds it through the tests\n"
        "# below alone.\n"
        "swift_library(\n"
        f'    name = "{name}{stem}Library",\n'
        "    testonly = True,\n"
        "    alwayslink = True,\n"
        f"    srcs = {srcs},\n"
        f"{data_attr}"
        f'    module_name = "{name}",\n'
        f"{copts_attr(name)}"
        f"{tags_attr}"
        f'    target_compatible_with = ["@platforms//os:{bazel_name}"],\n'
        f"{bazel_deps(simulator_deps(deps), testing=True, ios=True)}"
        ")\n\n"
        + (f"# A bundle in the {os_name} simulator, inside tools/{bazel_name}'s host app (HOSTED_SIMULATOR_TESTS),\n"
           f"# run by tools/{bazel_name}'s runner: rules_apple's own {os_name} runner only fails.\n"
           if hosted else
           f"# A hostless bundle in the {os_name} simulator, run by tools/{bazel_name}'s runner: rules_apple's own\n"
           f"# {os_name} runner only fails.\n")
        + f"# `{SIMULATOR_TEST_TAG}` runs one simulator test at a time (.bazelrc). PRODUCT_MODULE_NAME is the\n"
        "# runner's, not the tests': the module a --test_filter's Swift Testing suites are matched against.\n"
        f"{bazel_name}_unit_test(\n"
        f'    name = "{name}{stem}Simulator",\n'
        f'    env = {{"PRODUCT_MODULE_NAME": "{name}", {SERIAL_SUITES_ENV}}},\n'
        # The runner hands the simulator only the variables listed here, as rules_apple's does.
        f"{env_attr}"
        f'    size = "{TEST_SIZES.get(name, "medium")}",\n'
        f'    minimum_os_version = "{minimum}",\n'
        f'    runner = "//tools/{bazel_name}:runner",\n'
        "    tags = [\n" + "".join(f'        "{t}",\n' for t in tags + [SIMULATOR_TEST_TAG]) + "    ],\n"
        + (f'    test_host = "//tools/{bazel_name}:test_host",\n' if hosted else "")
        + "    # The simulator is the Mac's alone, so elsewhere `bazel test //...` skips the bundle.\n"
        f"    # {os_name} is the device build's, which builds it for the device below.\n"
        "    target_compatible_with = select({\n"
        '        "@platforms//os:macos": [],\n'
        f'        "@platforms//os:{bazel_name}": [],\n'
        '        "//conditions:default": ["@platforms//:incompatible"],\n'
        "    }),\n"
        f'    deps = [":{name}{stem}Library"],\n'
        ")\n"
        f"{device_bundle}\n"
        f"# The same bundle built and linked for {os_name} devices, which no simulator runs: the build is the\n"
        "# test.\n"
        "apple_device_build_test(\n"
        f'    name = "{name}{stem}Device",\n'
        '    size = "small",\n'
        f'    platform = "{bazel_name}",\n'
        f"{tags_attr}"
        "    # The device SDK is the Mac's alone.\n"
        "    target_compatible_with = select({\n"
        '        "@platforms//os:macos": [],\n'
        '        "//conditions:default": ["@platforms//:incompatible"],\n'
        "    }),\n"
        f'    targets = [":{name}{stem}{"DeviceBundle" if hosted else "Simulator"}"],\n'
        ")\n"
    )


def simulator_half_bazel(name, deps, srcs, tags, env_attr):
    """The same tests as test target `name`'s library, built for iOS and run in the simulator as well
    (SIMULATOR_TESTS): a library of their own, without the Mac's snapshot references, which
    rules_apple would flatten into the bundle as resources, but with its fixtures' bundle (RESOURCES),
    which it nests; and the ios_unit_test."""
    tags_attr = f"    tags = {tags},\n".replace("'", '"') if tags else ""
    data_attr = '    data = module_resources_data("Resources"),\n' if RESOURCES.get(name) else ""
    files = SIMULATOR_TEST_SOURCES.get(name)
    if files:
        srcs = "[" + ", ".join(f'"{f}"' for f in files) + "]" + (f' + [":{resources_target(name)}Accessor"]' if RESOURCES.get(name) else "")
    narrowed = ("# Only the files SIMULATOR_TEST_SOURCES names: the rest run on the Mac alone.\n" if files else "")
    return (
        "\n# The same tests in the iOS simulator (SIMULATOR_TESTS in scripts/modules.py), where the code\n"
        "# under `#if canImport(UIKit)` compiles. iOS only, so `bazel build //...` builds it through the\n"
        "# bundle below alone.\n"
        + narrowed +
        "swift_library(\n"
        f'    name = "{name}SimulatorLibrary",\n'
        "    testonly = True,\n"
        "    alwayslink = True,\n"
        f"    srcs = {srcs},\n"
        f"{data_attr}"
        f'    module_name = "{name}",\n'
        f"{copts_attr(name)}"
        f"{tags_attr}"
        '    target_compatible_with = ["@platforms//os:ios"],\n'
        f"{bazel_deps(simulator_deps(deps), testing=True, ios=True)}"
        ")\n\n"
        # tools/test_host:runner (tools/apple_simulator's rule) uninstalls the host before each run,
        # as the UI tests' runner does the app (tools/ui_test), so a change to the host runs too.
        "# Run inside the test host (tools/test_host), which gives windows a scene, by its runner, which\n"
        "# filters Swift Testing's tests too. PRODUCT_MODULE_NAME is the runner's, not the tests': the\n"
        f"# module a --test_filter's suites are matched against. `{SIMULATOR_TEST_TAG}` runs one simulator test\n"
        "# at a time (.bazelrc).\n"
        "ios_unit_test(\n"
        f'    name = "{name}Simulator",\n'
        f'    env = {{"PRODUCT_MODULE_NAME": "{name}", {SERIAL_SUITES_ENV}}},\n'
        # The runner hands the simulator only the variables listed here, as rules_apple's does.
        f"{env_attr}"
        f'    size = "{TEST_SIZES.get(name, "medium")}",\n'
        f'    minimum_os_version = "{IOS_MINIMUM}",\n'
        '    runner = "//tools/test_host:runner",\n'
        "    tags = [\n" + "".join(f'        "{t}",\n' for t in tags + [SIMULATOR_TEST_TAG]) + "    ],\n"
        "    # The simulator is the Mac's alone, so elsewhere `bazel test //...` skips the bundle.\n"
        "    target_compatible_with = select({\n"
        '        "@platforms//os:macos": [],\n'
        '        "//conditions:default": ["@platforms//:incompatible"],\n'
        "    }),\n"
        '    test_host = "//tools/test_host",\n'
        '    visibility = ["//visibility:public"],\n'
        f'    deps = [":{name}SimulatorLibrary"],\n'
        ")\n"
    )


def simulator_test_build_bazel(name, deps, size):
    """A test module run in the iOS simulator: its library, its snapshot references, its fixtures
    (RESOURCES) and the ios_unit_test."""
    resources_load, srcs_attr, _, resources = resources_bazel(name)
    generated_load, generated = generated_bazel(name)
    data_attr = ('    data = [":Snapshots"] + module_resources_data("Resources"),\n' if resources
                 else '    data = [":Snapshots"],\n')
    return (
        "# GENERATED by scripts/modules.py — edit the table there, then run `just modules`.\n\n"
        'load("@rules_apple//apple:ios.bzl", "ios_unit_test")\n'
        'load("@rules_apple//apple:resources.bzl", "apple_resource_bundle")\n'
        f"{generated_load}"
        f"{resources_load}"
        'load("//tools:swift_rules.bzl", "swift_library")\n\n'
        f"{generated}"
        "# The tests, run in the iOS simulator: the target depends on an iOS module (IOS_MODULES in\n"
        f"# scripts/modules.py). Tagged `{RELEASE_EXCLUDED_TAG}`, like every target but the speed-reliant ones.\n"
        "swift_library(\n"
        f'    name = "{name}Library",\n'
        "    testonly = True,\n"
        f"{srcs_attr}"
        f"{data_attr}"
        f'    module_name = "{name}",\n'
        f"{copts_attr(name)}"
        f'    tags = ["{RELEASE_EXCLUDED_TAG}"],\n'
        '    target_compatible_with = ["@platforms//os:ios"],\n'
        f"{bazel_deps(deps)}"
        ")\n\n"
        "# The snapshot references under __Snapshots__, which the tests read from their bundle\n"
        "# (tools/snapshots; `just record-snapshots` rewrites them).\n"
        "apple_resource_bundle(\n"
        '    name = "Snapshots",\n'
        "    testonly = True,\n"
        '    structured_resources = glob(["__Snapshots__/**"], allow_empty = True),\n'
        f'    tags = ["{RELEASE_EXCLUDED_TAG}"],\n'
        ")\n\n"
        # tools/test_host:runner, with no uninstall: simulator_half_bazel says why.
        "# `bazel test` and the generated Xcode project both run this bundle in the simulator, inside the\n"
        "# test host (tools/test_host), which gives windows a scene; `bazel test` through its runner, which\n"
        "# filters Swift Testing's tests too.\n"
        f"# `{SIMULATOR_TEST_TAG}` runs one simulator test at a time (.bazelrc).\n"
        "ios_unit_test(\n"
        f'    name = "{name}",\n'
        # On one line and straight after the name, where scripts/mutate.py's pattern expects it.
        f"    env = {{{SERIAL_SUITES_ENV}}},\n"
        f"{env_inherit_attr(name)}"
        f'    size = "{size}",\n'
        f'    minimum_os_version = "{IOS_MINIMUM}",\n'
        '    runner = "//tools/test_host:runner",\n'
        f'    tags = [\n        "{RELEASE_EXCLUDED_TAG}",\n        "{SIMULATOR_TEST_TAG}",\n    ],\n'
        "    # The simulator is the Mac's alone, so elsewhere `bazel test //...` skips the bundle.\n"
        "    target_compatible_with = select({\n"
        '        "@platforms//os:macos": [],\n'
        '        "//conditions:default": ["@platforms//:incompatible"],\n'
        "    }),\n"
        '    test_host = "//tools/test_host",\n'
        '    visibility = ["//visibility:public"],\n'
        f'    deps = [":{name}Library"],\n'
        ")\n"
        f"{resources}"
    )


def test_build_bazel(name, deps):
    size = TEST_SIZES.get(name, "small")
    if simulator_only(name):
        # Booting a simulator takes much of a minute on its own.
        return simulator_test_build_bazel(name, deps, TEST_SIZES.get(name, "medium"))
    simulator = name in SIMULATOR_TESTS
    platforms = [platform for platform in apple_simulator_platforms() if name in platform[2]]
    resources_load, _, _, resources = resources_bazel(name)
    performance_load, _, _, performance_resources = resources_bazel(performance_target(name)) if name in PERFORMANCE_TESTS else ("", "", "", "")
    resources_load = resources_load or performance_load
    generated_load, generated = generated_bazel(name)
    header = (
        "# GENERATED by scripts/modules.py — edit the table there, then run `just modules`.\n\n"
        + ('load("@rules_apple//apple:ios.bzl", "ios_unit_test")\n' if simulator else "")
        + 'load("@rules_apple//apple:macos.bzl", "macos_unit_test")\n'
        + "".join(f'load("@rules_apple//apple:{p[0]}.bzl", "{p[0]}_unit_test")\n' for p in sorted(platforms))
        + generated_load
        + resources_load
        + 'load("//tools:swift_rules.bzl", "swift_library", "swift_test")\n'
        + ('load("//tools/apple_simulator:device_build_test.bzl", "apple_device_build_test")\n' if platforms else "")
        + "\n"
        + generated
    )
    excluded_note = (
        f"Tagged `{RELEASE_EXCLUDED_TAG}`: none of these relies on speed, so\n"
        "# `--config=release` neither builds nor runs them (.bazelrc).\n"
    )
    header += "".join(macro_library_bazel(d) for d in deps if is_macro(d))
    if name not in PERFORMANCE_TESTS:
        return (header + "# The tests, built once and linked into two runners.\n# " + excluded_note
                + test_targets_bazel(name, deps, size, swift_srcs(name), [RELEASE_EXCLUDED_TAG], simulator, platforms=platforms)
                + resources)
    return (
        header
        + "# The tests, built once and linked into two runners; the speed-reliant ones, in Performance/, are\n"
        + f"# {performance_target(name)} below. " + excluded_note
        + test_targets_bazel(name, deps, size, 'glob(["**/*.swift"], exclude = ["Performance/**"])', [RELEASE_EXCLUDED_TAG], simulator,
                             platforms=platforms)
        + "\n# The speed-reliant tests (PERFORMANCE_TESTS in scripts/modules.py): debug and `--config=release`\n"
        + "# both run them.\n"
        + test_targets_bazel(performance_target(name), deps, PERFORMANCE_TEST_SIZE, 'glob(["Performance/**/*.swift"])', [],
                             environment=name)
        + resources
        + performance_resources
    )


def performance_tests_bzl():
    packages = "".join(f'    "Tests/{name}",\n' for name in PERFORMANCE_TESTS)
    return (
        '"""GENERATED by scripts/modules.py (PERFORMANCE_TESTS) — edit the list there, then run `just modules`."""\n\n'
        "# The test packages that also hold a speed-reliant target, `<Name>PerformanceTests` built from\n"
        "# Performance/, which the root BUILD.bazel cannot find from the directory layout alone.\n"
        f"PERFORMANCE_TEST_PACKAGES = [\n{packages}]\n"
    )


def live_tests_bzl():
    packages = "".join(f'    "Tests/{name}",\n' for name in LIVE_TESTS)
    return (
        '"""GENERATED by scripts/modules.py (LIVE_TESTS) — edit the list there, then run `just modules`."""\n\n'
        "# The test packages that reach a live service: the root BUILD.bazel leaves them out of the\n"
        "# Xcode project's \"All tests\" scheme.\n"
        f"LIVE_TEST_PACKAGES = [\n{packages}]\n"
    )


def executables_bzl():
    packages = "".join(f'    "Sources/{e[0]}",\n' for e in EXECUTABLES)
    return (
        '"""GENERATED by scripts/modules.py (EXECUTABLES) — edit the table there, then run `just modules`."""\n\n'
        "# The source packages that hold a swift_binary rather than a library: the root BUILD.bazel\n"
        "# leaves them out of the docs and launches them from the Xcode project.\n"
        f"EXECUTABLE_PACKAGES = [\n{packages}]\n"
    )


def examples_bzl():
    packages = "".join(f'    "Sources/{name}",\n' for name in EXAMPLE_MODULES)
    return (
        '"""GENERATED by scripts/modules.py (EXAMPLE_MODULES) — edit the table there, then run `just modules`."""\n\n'
        "# The source packages of example modules, which have no DocC archive: the root BUILD.bazel\n"
        "# leaves them out of the docs.\n"
        f"EXAMPLE_PACKAGES = [\n{packages}]\n"
    )


def ios_bzl():
    modules = "".join(f'    "Sources/{name}",\n' for name in IOS_MODULES)
    tests = "".join(f'    "Tests/{name}",\n' for name, _ in TEST_TARGETS if simulator_only(name))
    return (
        '"""GENERATED by scripts/modules.py (IOS_MODULES) — edit the table there, then run `just modules`."""\n\n'
        "# The source packages only iOS builds, which the docs leave out.\n"
        f"IOS_PACKAGES = [\n{modules}]\n\n"
        "# The test packages run in the simulator: each holds one ios_unit_test, named after the package,\n"
        "# which Xcode runs too.\n"
        f"SIMULATOR_TEST_PACKAGES = [\n{tests}]\n"
    )


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def main():
    duplicates = duplicate_definitions()
    if duplicates:
        sys.exit(f"scripts/modules.py defines {', '.join(duplicates)} more than once (a template update "
                 "can merge a second copy in); keep one, holding this project's rows, and delete the other")
    check()
    # Before the record is rewritten: it names the versions the sites hold now.
    replace_swift(ROOT, recorded_swift(ROOT) or (SWIFT, SWIFT_TOOLCHAIN), (SWIFT, SWIFT_TOOLCHAIN))
    write(os.path.join(ROOT, "tools", "swift_version.bzl"), swift_version_bzl())
    for name, _, description, deps in MODULES:
        d = os.path.join(ROOT, "Sources", name)
        write(os.path.join(d, "BUILD.bazel"), build_bazel(name, description, deps) + sources_bazel())
        # Bazel rejects a module with no sources. Until a module has real
        # sources, it carries a file holding only its description.
        if not any(fn.endswith(".swift") for _, _, fns in os.walk(d) for fn in fns):
            write(os.path.join(d, f"{name}.swift"), f"// {name}: {description}\n")
    for name, deps in TEST_TARGETS:
        d = os.path.join(ROOT, "Tests", name)
        write(os.path.join(d, "BUILD.bazel"), test_build_bazel(name, deps) + test_sources_bazel())
        # Performance/ tests left out of PERFORMANCE_TESTS would be compiled into the module's own
        # target, which release skips; a listed target without them would be empty.
        performance = os.path.join(d, "Performance")
        has_performance = any(fn.endswith(".swift") for _, _, fns in os.walk(performance) for fn in fns)
        assert has_performance == (name in PERFORMANCE_TESTS), \
            f"{name}: Performance/ holds Swift sources exactly when the target is in PERFORMANCE_TESTS"
    for name, description, deps in EXECUTABLES:
        d = os.path.join(ROOT, "Sources", name)
        write(os.path.join(d, "BUILD.bazel"), executable_build_bazel(name, description, deps) + sources_bazel())
    for name, _, description, deps in MACROS:
        write(os.path.join(ROOT, "Sources", name, "BUILD.bazel"), macro_build_bazel(name, description, deps))
    write(os.path.join(ROOT, "Tests", TEST_SUPPORT, "BUILD.bazel"), test_support_build_bazel() + test_sources_bazel())
    write(os.path.join(ROOT, "tools", "executables.bzl"), executables_bzl())
    write(os.path.join(ROOT, "tools", "examples.bzl"), examples_bzl())
    write(os.path.join(ROOT, "tools", "macros.bzl"), macros_bzl())
    write(os.path.join(ROOT, "tools", "performance_tests.bzl"), performance_tests_bzl())
    write(os.path.join(ROOT, "tools", "live_tests.bzl"), live_tests_bzl())
    names = [m[0] for m in umbrella_modules()]
    if umbrella():
        directory = os.path.join(ROOT, "Sources", PROJECT)
        write(os.path.join(directory, "BUILD.bazel"), build_bazel(PROJECT, f"Umbrella: `import {PROJECT}` imports every module.", names,
                                                             # The landing catalog may link a module left out of the umbrella.
                                                             linked=NON_UMBRELLA_MODULES) + sources_bazel())
        write(os.path.join(directory, f"{PROJECT}.swift"),
              f"// GENERATED by scripts/modules.py.\n//\n// Umbrella: `import {PROJECT}` imports every module.\n\n"
              + "".join(umbrella_import(n) for n in names))
    write(os.path.join(ROOT, "swift", "Package.swift"), dependency_manifest())
    write(os.path.join(ROOT, "tools", "ios.bzl"), ios_bzl())


if __name__ == "__main__":
    main()
