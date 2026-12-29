# MigraineTracker: notes for coding agents

MigraineTracker is an iPhone app for people whose migraines follow changes in barometric
pressure (the owner's father and wife to start with). It records the pressure where the person
is and keeps a long history of it, from the iPhone's sensors (the barometer above all) and from
national weather sources, US-only for now, with other countries when their data is easy to get.
The person logs a migraine with one tap, and a model trained on the device from their own history
predicts when the next one is likely. It optimizes for being easy to read and use: text at the
standard iOS sizes that grows with Dynamic Type, one main button a screen, dark mode. The history shows as a histogram and the pressure around them as a map.
GPL-3.0 licensed. Swift 6.4 (minimum).
Bazel is the only build: there is no root `Package.swift`, and SwiftPM only resolves the external
packages Bazel uses (`swift/Package.swift`). `README.md` is the user-facing overview.

This file came from a project template. Sections marked *default* describe how the owner likes
every project built; delete a rule only when it cannot apply here, and say so in the commit.

## Layout

```
Sources/<Module>/                One directory per module, each with a generated BUILD.bazel
Sources/MigraineTracker/             Umbrella module (@_exported imports) and the landing DocC catalog
Tests/<Module>Tests/             One test target per module; Performance/ holds speed-reliant tests
Sources/BarometerService/        The barometer behind a @Mockable service, and PressureReading, the reading every source shares (weather, air quality, place, device), with the rules for which reading supersedes another
Sources/Onboarding/              Which onboarding pages there are and which the person has seen
Sources/OptionalFeatures/        The features a person can turn on under Try new features, and their picks (Optional features, below)
Sources/PressureUnits/           The units pressure and temperature are shown in, and the format styles every screen writes them with
Sources/PressureTrend/           Whether pressure is rising, steady or falling, its arrows, words and thresholds; what the forecast says of the day ahead (pure)
Sources/PressureHistogramModule/ How often one source's readings stood in each pressure range (pure)
Sources/CalloutPlacementModule/  Where the callout of a moment picked on a chart stands (pure)
Sources/PressureTimelineModule/  The history and forecast as lines with gaps, the moments a finger selects, where the barometer departs from the weather, and the start a backdated migraine takes (pure)
Sources/EnvelopeEncryption/      The data keys health records are sealed with, kept in the Keychain, and the gate on making a new one
Sources/KeySharing/              The data keys shared between the person's devices through CloudKit, only ever as X-Wing envelopes
Sources/PressureHistory/         The sealed store of readings on the device: merging, compaction, sync marks; never a forecast
Sources/MigraineLog/             The sealed store of logged pain, its kinds and triggers, tombstones and merging, and the preference for the main kind
Sources/Hunches/                 The rules a person writes about what comes before their pain, and their sealed store
Sources/CloudSync/               The readings, the log and the hunches kept the same on the person's devices through CKSyncEngine
Sources/WatchTransfer/           What travels between the watch and the iPhone (migraines, pressure reports, barometer, movement, answers), and who reads each message
Sources/Announcements/           What a screen has VoiceOver say after a tap, behind a @Mockable service
Sources/WatchHomeFeature/        The watch's one screen (watchOS, outside the umbrella)
Sources/PressureWidgetFeature/   The watch's complications and Smart Stack widgets (outside the umbrella)
Sources/CalendarService/         How busy each day of the person's calendar is, counts and times alone, and the app's own switch for using it
Sources/WatchMovement/           How much the watch moves by the hour, and the iPhone's sealed store of those hours
Sources/TrainingSetModule/       The hourly examples a model learns from: every feature, how each is computed and when it is missing (pure)
Sources/MigrainePrediction/      The model (Bayesian logistic regression), the risk and its levels, matches with past migraine days, and the rules for when to notify (pure)
Sources/InsightsModule/          What came before the person's episodes more often than on ordinary days: patterns, the early look, the weather around each, hunch checks (pure)
Sources/LocalNotificationsModule/ The device's own notifications behind a @Mockable seam, the same in both apps
Sources/RiskQuestionModule/      The question a high risk asks and its answers, the same on the iPhone and the watch (pure)
Sources/RiskWords/               The words for a risk and for a match, for Home and Siri
Sources/MigraineRiskService/     Each kind's risk now, the models it fits and keeps sealed, and every notification it leads to
Sources/SiriIntents/             All of the iPhone app's App Intents and App Shortcuts (outside the umbrella)
Sources/WatchSiriIntents/        All of the watch app's App Intents and App Shortcuts (outside the umbrella)
Sources/IntentSupport/           What the two intent modules share: the gate intents wait at, and spoken times, pressures and ages. No intents
Sources/SampleData/              A seeded week of made-up pressure and migraines (pure)
Sources/SampleDataDrawer/        The debug drawer's entries that load or clear the sample week (debug builds, iOS)
Sources/MedicationEventsDrawer/  The debug drawer's list of Health's medication events, never a name (debug builds, iOS)
Sources/RemoteLogging/           The app's log entries sent to Axiom while the person shares, never those in the category OnDevice
Sources/Telemetry/               Spans, timers and failure counts of the app's own work, and the only attributes they may carry
Sources/TelemetryExport/         What Telemetry records, sent to Axiom over OTLP while the person shares
Sources/UsageAnalyticsDrawer/    Usage events shown in the debug drawer (debug builds)
Sources/SharingRecord/           The sealed record of everything the app has sent, for Settings to show
Sources/PostHogFlags/            Remote feature flags from PostHog, asked for only while the person shares
Sources/UsageAnalytics/          Usage events (never health data), the consent to share, anonymous identifiers, and delivery to PostHog
Sources/CrashReporting/          Crash reports to Sentry, scrubbed, only while the person shares (Apple platforms, outside the umbrella)
Sources/CrashReportingDrawer/    The debug drawer's test crash report (debug builds, outside the umbrella)
Sources/DesignSystem/            Colors, fonts, spacing and the components every iPhone screen draws with (iOS)
Sources/TriggerFeature/          "Anything that came before it?", the toggles Home and History show after logging (iOS)
Sources/PainKindFeature/         "What kind of pain?", the picker Home and History share (iOS)
Sources/HealthService/           Apple Health: headaches written and read, the kinds predictions learn from, medications, and the app's own switches for each
Sources/HealthTimelineModule/    Sleep and heart rate variability over a span, each against the person's usual, for All weather (pure)
Sources/MigraineLogging/         Logging with Undo, the copy to Health, retried failures and trigger edits, shared by Home and History
Sources/LocationService/         Roughly where the person is: a @Mockable service over Core Location, a Factory
Sources/WeatherHistory/          Open-Meteo's hourly weather, past and forecast, and which hours to ask for
Sources/AirQualityHistory/       Open-Meteo's hourly air quality, past and forecast
Sources/HistoryBackfill/         Fills the history's missing hours with weather and air quality, and says when (foreground, timer, background refresh)
Sources/AllWeatherChart/         The one chart of every series over each other, its key and legend, which History and Home draw, and the pieces History's other charts share (iOS)
Sources/HomeFeature/             The home screen: pressure now, its trend and forecast, the risk, and the buttons that log pain (iOS)
Sources/HistoryFeature/          The history screen: the charts, their moments and callouts, histograms, and the log and its editing (iOS)
Sources/InsightsFeature/         The insights screen: the latest episodes, patterns and hunches, and all their words (iOS)
Sources/SummaryWriting/          The Insights summary's words, from a template or the on-device model, which may add no fact
Sources/SettingsFeature/         The settings list and its pages (iOS)
Sources/OnboardingFeature/       The onboarding's pages, permissions and sources (iOS)
Sources/RootFeature/             RootView: the onboarding, the tab bar and its four screens, and the card of changes that weren't saved (iOS)
Apps/MigraineTracker/            The iOS app, iPhone and iPad: the composition root, Info.plist, entitlements and the debug drawer's trigger
Apps/MigraineTrackerSmokeTests/      The XCUITest targets, against the built app. SmokeTests: a first launch through the onboarding, a migraine and every screen; and the units picked in Settings showing on Home (over the debug drawer's sample week), whose buttons and tabs answer the first tap; on an iPhone and on an iPad (MigraineTrackerSmokeTestsIPad, tools/ui_test:ipad_runner). SpotlightTests (MigraineTrackerSpotlightTests, tools/ui_test:spotlight_runner): phrases for Siri typed into Spotlight, each answered in the app's words, and the one headache they log in History (`just smoke`)
Apps/MigraineTrackerWatch/           The Apple Watch app the iOS app embeds: its composition root (the watch's migraine log on disk, the report's Keychain store, Siri's IntentGate opened right after them, WatchSiriIntents linked and named in `app_intents`, MigraineSender, PressureReportReceiver and PressureReportKeeper run at launch, and WatchRiskQuestionResponder registered on the notification center before it finishes launching; MovementRecorder and PressureReportRequester run each time the app comes to the front; WatchBackgroundDelivery awaited in the WatchConnectivity background task) and WatchRootView as its first view; Apps/MigraineTrackerWatchLaunchTests its launch check
Apps/MigraineTrackerWatchWidget/     The watch app's WidgetKit extension (watchos_extension, an app extension): its composition root registers the report's Keychain store and shows PressureWidget. Both targets name the shared Keychain group in their entitlements: `SIMULATOR.` in Simulator.entitlements, `$(AppIdentifierPrefix)` in Device.entitlements, which the team's wildcard profile covers
tools/snapshots/                 assertBazelSnapshot: snapshot references read from the test bundle under Bazel, the view laid out in its own window first; Tests/, its tests
tools/test_host/                 The empty app every simulator test runs inside, so windows get a scene, and their runner
tools/ui_test/                   The runner every UI test (`ios_ui_test`) takes, or its pre-action for one's own: it uninstalls the app first; the iPad's, and the one for SpotlightTests, on an iPhone Air no other test uses
tools/watchos/                   The watchOS simulator tests' runner (WATCH_SIMULATOR_TESTS) and the hosted ones' app
tools/apple_simulator/           The runner rule those take, the host apps' code, and the rule that builds the tests for devices; boot-test-simulator.sh, which CI runs to boot the runner's iPhone and watch simulators before the tests
tools/iphone/                    The scripts `just phone-install` and `just phone-provision` run, and their test
tools/testflight/                The scripts `just testflight` runs (the credentials check, the CloudKit Production schema check, the build number, the changelog) and `just app-store-metadata` runs (the same check, then check-listing.py, which checks the listing's required fields, length limits, categories and screenshot sizes and uploads nothing), and their test
.github/workflows/deploy.yml     CI: every push to main runs `just test`, then `just testflight`, on GitHub's Xcode 27 macOS runner, and pushes the build's tag
fastlane/                        The Fastfile `just testflight` runs through Bundler (Gemfile): the certificate and App Store profiles, the upload, the group Testers and Beta App Review; and the App Store listing: metadata/ (deliver's text files: name, subtitle, description, keywords, URLs, categories, copyright), screenshots/en-US (`just app-store-screenshots`: Tests/RootFeatureTests/AppStoreScreenshots.swift draws Home, History, Insights and the onboarding from four SampleWeeks at the 6.9-inch iPhone's and 13-inch iPad's sizes, a suite skipped unless APP_STORE_SCREENSHOTS_DIR is set), age_rating.json and app_privacy_details.json (matching docs/privacy and PrivacyInfo.xcprivacy), which `just app-store-metadata` (the app_store_metadata lane, deliver with the API key, no build, no submission) and `just app-store-privacy` (the app_privacy lane, which needs an Apple ID sign-in) upload; the icon comes from the build
docs/privacy/                    The privacy policy, published on GitHub Pages; TestFlight's test information links it
tools/app_icon/                  The scripts `just app-icon` and `just app-header` run: the App Store product page header (fastlane/header, 3840 x 1646, the icon's low centered in the art safe area over the wider map's fainter isobars), and the app icon into Apps/MigraineTracker's AppIcon.icon: isobars closing in around a low, crowded on the side of a cold front sweeping out of it, in the front blue on the night slate (light), on transparency (dark) and in grays (tinted); the watch app takes the same icon (the app_icon filegroup)
tools/lint.bzl                   `just lint`: SwiftLint (.swiftlint.yml) and a11y-check over first-party targets
Tests/MigraineTrackerTestSupport/    Shared test fixtures (data only)
scripts/modules.py               The module graph
scripts/mutants/<Module>.py      Planted bugs for `just mutate <Module>` (scripts/mutate.py)
tools/                           Bazel rule wrappers (warnings as errors, Swift 6 mode), DocC rules;
                                 tools/bazel (BuildBuddy, sweeping stale output bases)
docs/agents/                     How-tos for one kind of change each, linked from below
docs/agents/modules/             What each module does in detail, a file a module (Module details, below)
```

### Module details

Each line above only names a module. How it behaves, its limits and its edge cases are in
`docs/agents/modules/<Module>.md` (the app's in `MigraineTrackerApp.md`). Read a module's file before
you change it or rely on more than its line says; `grep -l <Type> docs/agents/modules/*.md` finds the
file that covers a type. A change to what a module does updates its file in the same commit, one point
a bullet. The lines here stay under 300 characters, and this file under 100,000.

Rules that hold across modules:

- What the person logged, their health, medications, calendar, place, hunches and risk never go into
  a usage event, a log entry that can leave the device, a span or a metric. A new event or property
  gets its words, and `TrackingPlanTests` pins it.
- Whatever reports on the app's use (events, logs, performance data, crashes, flag checks) waits for
  the one consent (`AnalyticsClient.isGranted`), and all but crash reports is recorded in
  `SharingRecordStore`. CloudKit holds only sealed records and wrapped keys.
- Health records are sealed on disk under EnvelopeEncryption's keys. A new sealed layout gets a new
  number, and every older layout still opens.
- A forecast is never kept in the history. A reader of the weather series drops superseded readings
  (`removingSuperseded()`), so an hour's estimate never counts beside its settled reading.
- The app writes to Health only through MigraineLogging's `HealthSync`. On the iPhone only
  `WatchInbox` reads what the watch sends.
- App Intents go in `SiriIntents` or `WatchSiriIntents` alone, as the build reads one module for each app.

### Module graph

`scripts/modules.py` is the source of truth for modules, their dependencies, test targets,
external packages and platforms. `just modules` regenerates every `BUILD.bazel`, the umbrella
module and `swift/Package.swift` (the packages Bazel resolves) from it. Never edit the generated
files by hand.
`just modules` refuses a table or function defined twice, as a template update can leave one:
keep the definition holding the project's rows.

- A module name takes a `Module` suffix only when it would otherwise equal its main type's name
  (`GreetingModule` would hold `Greeting`). No catch-all modules ("Core", "Utilities").

Before a change to the graph, read its how-to in `docs/agents/`:

- `module-graph.md`: modules, test targets, executables, external packages and mocks.
- `resources.md`: a module's resources, a test target's fixtures.
- `generated-sources.md`: Swift sources generated at build time.
- `macros.md`: macros and their compiler plugins, which a compile-failure fixture loads from its deps.
- `swift-version.md`: raising the Swift floor.

## Commands

Every shell command gets a timeout. macOS has no `timeout`; use
`perl -e 'alarm 1800; exec @ARGV' <command>`.

| Command | Does |
|---|---|
| `just build` / `just test` | Build / test everything (debug) |
| `bazel test //Tests/XTests` | One test target (`just test-one //Tests/XTests`) |
| `just filter <pattern>` | Tests whose name matches |
| `<VARIABLE>=… just live-test [bazel flags]` | The live tests (`LIVE_TESTS`), which reach real services with a credential from the environment; `just test` never runs them |
| `just mutate <Module> [--all]` | Mutation testing through Bazel: every planted bug in `scripts/mutants/<Module>.py` must be caught; caught ones stay cached, pinned to their tests in `<Module>.pins.json` |
| `just test-release` | `--config=release`: builds and runs only the `XPerformanceTests` targets; the Mac runs it before each push, CI doesn't |
| `just modules` | Regenerate build files from `scripts/modules.py` |
| `just sources` | Rewrite the checked-in copies of generated sources (`GENERATED_SOURCES`), which each `<Name>_test` checks |
| `just resolve` | Re-resolve the external packages (`swift/Package.resolved`) after editing `PACKAGES` |
| `just docs` | Combined DocC site into `.build/docs` |
| `just generate` | Xcode project from the Bazel graph, in `xcode/` |
| `just buildbuddy-key` | Store the BuildBuddy key in the Keychain (once per Mac; builds then use the remote cache) |
| `just axiom-token` | Store the Axiom API token in the Keychain (once per Mac); the phone install recipes build it into the app, which sends nothing without it |
| `just cloudkit-token` | Store the CloudKit management token in the Keychain (once per Mac); `just testflight` checks the Production schema with it, and skips the check without it |
| `just template-update` | Merge the project template's changes since `.template.json`'s commit; resolve conflicts, then `just modules`, `just test` |
| `just run` | The app in the simulator (`bazel run //Apps/MigraineTracker`; .bazelrc names the device) |
| `just lint` | SwiftLint and a11y-check over every first-party target; `just test` runs it first |
| `just smoke` | The XCUITest smoke tests: the built app in the iPhone and iPad simulators, and phrases for Siri typed into Spotlight in a third |
| `just run-watch`, `just watch-smoke` | The Apple Watch app in the watch simulator, without the iPhone app; its launch check, a test hosted in it |
| `just phone-provision [udid]` | Once per new iPhone: Xcode's automatic signing registers it and makes the app's provisioning profile |
| `just phone-install [udid]`, `just phone-install-release [udid]` | Install and launch a debug (or optimized) build on the connected iPhone, waiting up to `PHONE_UNLOCK_WAIT` seconds for it to be unlocked |
| `just testflight` | Build, sign and upload to TestFlight, give the build to the external group Testers and submit it for Beta App Review (after `just asc-key` and `just beta-contact` once) |
| `just app-store-screenshots`, `just app-store-check` | Draw the App Store screenshots from sample data into fastlane/screenshots/en-US; check the listing in fastlane/ without uploading |
| `just app-store-metadata`, `just app-store-privacy` | Upload the listing's text, age rating and screenshots (never a build or a submission for review); upload and publish its App Privacy answers, signing in with an Apple ID |
| `just sentry-upload-dsyms` | After `just phone-install-release`, which leaves the release build's dSYMs in `.build/dsyms`: uploads them to Sentry (org mergeward, project headfront) with `sentry` or `sentry-cli`, the token from `HEADFRONT_SENTRY_AUTH_TOKEN`, the Keychain's `headfront-sentry-auth-token` or the CLI's login, skipping with a line when there's none |
| `just ci-secrets` | Set every secret `.github/workflows/deploy.yml` needs with `gh secret set`, each from the Keychain through a pipe, the Apple Distribution certificate exported as a p12 under a new password; prints the names set and any missing |
| `gh run watch <run id>` | Follow the deploy run of a pushed commit (`gh run list --workflow deploy.yml --commit <sha>` finds it) |
| `just record-snapshots` | Re-record every snapshot reference after a change to how a screen looks |
| `bazel query 'rdeps(//Tests/..., //Sources/X)'` | Test targets affected by a change to X |

- Debug is the default configuration. Every test target except the `XPerformanceTests` ones is
  tagged `debug-only`, which `--config=release` filters out.
- A test that bounds wall-clock time, or runs a large input under `.timeLimit`, belongs in
  `Tests/X/Performance/`.
- Release builds use their own output base (see the justfile). Don't create other output bases
  or copies of the repo, and shut down any extra Bazel server you start.
- `tools/load-gate` (a Claude Code hook) holds a command that builds or tests while the machine
  is busy, and says how long it waited. A `run_in_background` command waits in its own job, so the
  session stays free. `LOAD_GATE=off` turns it off; its docstring has the rest.
- Run suites through Bazel. There is no SwiftPM package to `swift test`.
- A subagent runs only the build and tests its change touches, and leaves any run of more than a
  few minutes, in the background too, to the main session. A subagent's prompt cache lasts 5
  minutes and the main session's an hour; a subagent that waits longer pays for its whole context
  again.
- First-party warnings are errors (`tools/swift_rules.bzl`); dependencies build quietly. Fix the
  warning, never suppress it. DocC's are too: `just docs` fails on a link that doesn't resolve.
- Exit tests (`#expect(processExitsWith:)`) go in files of their own, apart from the other tests.
- A test target in `WATCH_SIMULATOR_TESTS`, `TVOS_SIMULATOR_TESTS` or `VISIONOS_SIMULATOR_TESTS`
  (`scripts/modules.py`) runs in that simulator (`<Target>WatchSimulator`, `TVSimulator`,
  `VisionSimulator`) and is built and linked for its devices (`<Target>WatchDevice`, ...), under
  `just test` on a Mac with the runtime of Xcode's SDK for it installed; Linux skips both. Its exit
  tests sit under `#if !os(iOS) && !os(watchOS) && !os(tvOS) && !os(visionOS)`. A test of code
  that needs a running app or a scene, or of views ViewInspector hosts, goes in
  `HOSTED_SIMULATOR_TESTS` too, and runs inside `tools/<platform>:test_host`.
  `docs/agents/module-graph.md` has the rest.

## App

The app is `Apps/MigraineTracker`: the composition root and nothing else. Screens live in feature
modules, which build on services, which hold no UI (Seams and composition, below).

- **The debug drawer** (DebugDrawer, Building blocks) is attached at the root view and opens on
  Control-D or two fingers held still for a second (a recognizer on the window that takes no touch
  from other gestures), in debug builds only. Debug-only tools are plugins installed from the
  composition root's `init()` (a plugin's product in the app's `BUILD.bazel`, its `install…()` call
  under `#if DEBUG`), never a screen or gesture of their own. Release builds compile it to no-ops.
- A module that imports SwiftUI or UIKit for its views goes in `IOS_MODULES` (`scripts/modules.py`)
  as well as `MODULES`. Bazel builds it for the simulator only; the umbrella and the docs leave it
  out, and anything that depends on it must be iOS too. A service stays out of
  `IOS_MODULES`, so its tests run on the Mac, fast, as `swift_test`.
- A test target that depends on an iOS module (or on a label such as
  `//tools/snapshots:BazelSnapshotTesting`) runs in the simulator as an `ios_unit_test` hosted by
  `tools/test_host`, with `__Snapshots__` packaged into its bundle.
  A service whose module also holds UIKit code (`#if canImport(UIKit)`) keeps its tests on the Mac
  and runs them in the simulator too through `SIMULATOR_TESTS` (`docs/agents/module-graph.md`),
  rather than depending on a label to get there; `SIMULATOR_TEST_SOURCES` names the files of those
  tests, so the simulator builds and runs only them. Each simulator target costs minutes on CI to
  install and launch its host, so a test that can run on the Mac runs there.
- **A view is a function of its state.** The state is one enum (`ViewState`) with a case per
  screen the view can show, set in one place from what the service returned. The view resolves its
  service and clock with `@ConstructorInjected`. Work starts in `.task` (`.task(id:)` restarts it
  when its input changes) and checks `Task.isCancelled` before writing state.
- **View tests** use ViewInspector: host the view (`ViewHosting.host`), act through
  `sut.inspection.inspect` (`setInput`, `tap`), advance the `TestClock`, then inspect what it shows.
  They run `@MainActor`, `.serialized`, under `withMainSerialExecutor`, each with its own
  `withTestContainer`. The main actor rules out a test's own serial executor (Tests), and
  `withMainSerialExecutor`'s process-wide hook is safe here because only Bazel runs these
  targets, one process per target, and one suite at a time within it
  (`SERIAL_SUITES_ENV` in `scripts/modules.py`). `.serialized` orders only the tests of its own
  suite, and Swift Testing would otherwise run a target's suites side by side, swapping the hook
  under each other. The view's `let inspection = Inspection<Self>()` and its `.onReceive` are the
  one hook production code carries for tests.
- **Snapshot tests** pin how each state renders: light and dark, and Dynamic Type at `.xSmall` and
  `.accessibility5`, through `assertBazelSnapshot`. Each screen also has an `<Screen>IPadSnapshotTests`
  suite at `.iPadPro11(.landscape)` with `horizontalSizeClass = .regular`, pinning its regular-width
  layout. Each sets every trait it renders by, the color
  scheme included, or the image takes the simulator's own setting. Each sets the same traits on the window it hosts
  the view in (`window.traitOverrides`, before `rootViewController`), or `assertBazelSnapshot` reports it: SwiftUI
  can leave a text drawn at the size the window first gave it. A view whose large symbols come out white passes
  `redrawsSymbols: true`. A snapshot is worth only what a
  person reads in it, so look at every recorded image before committing it. After a change to how a
  screen looks, `just record-snapshots`, then review the changed images in `git diff`.
- **The smoke tests** (`Apps/MigraineTrackerSmokeTests`) are the one use of XCUITest and of XCTest.
  `SmokeTests`: launch the app, do the main thing, see the result; and pick each unit, then see Home
  show it and its buttons and tabs answer the first tap. Everything else is proved by view and
  snapshot tests, which are fast and deterministic. `just smoke` after a change to the app target or
  to how screens connect. Its runner, `//tools/ui_test:runner`, uninstalls the app first, since an
  install over an earlier one can keep the old binary; any other `ios_ui_test` takes it too, and a
  runner of the project's own takes `pre_action = "//tools/ui_test:uninstall_apps"`.
  `SpotlightTests` proves the system finds and runs the App Shortcuts: it types phrases for Siri into
  Spotlight, taps the shortcut each brings up and reads the answer. It can't ask Siri, since the
  iPhone simulator has none of the language models Siri matches an app's phrases with, and
  `XCUIDevice.shared.siriService` gets answers from the web. So Siri recognizing a spoken phrase, and
  its answers on a locked iPhone, are checked by hand on a device. Its first run on a simulator just
  made takes minutes longer, while the simulator indexes the app's shortcuts. Change its expected
  answers with the words in `SiriIntents` and `RiskWords`.
- **The Apple Watch app** (`Apps/MigraineTrackerWatch`) is a single-target watchOS app that the iPhone
  app embeds (its `watch_application`). It uses the iPhone app's services, but its screen is its
  own: `IOS_MODULES` build for iOS alone, so the screen lives in `WatchHomeFeature`, a module
  outside `IOS_MODULES` and the umbrella, whose tests run hosted in the watch simulator
  (`HOSTED_SIMULATOR_TESTS`). A suite there whose tests can open a sheet takes the
  `.hostedViewsGone` trait (`Tests/WatchHomeFeatureTests/HostedViewsGoneTrait.swift`), which ends each
  test only once its screen and sheet have gone. swift-snapshot-testing has no image strategy on watchOS, so the
  watch screen has view tests and no snapshots. A SwiftUI module the watch app uses goes in
  `IOS_MODULES` and in `WATCH_MODULES` (`scripts/modules.py`), which builds it for watchOS as well;
  `just modules` refuses a watch target that depends on any other iOS module. Its
  bundle ID is the iPhone app's with `.watchkitapp` after it, and its Info.plist names the iPhone
  app's in `WKCompanionAppBundleIdentifier`: change all three together. It builds at
  `WATCHOS_MINIMUM` (`just modules` checks). A service it uses lists its test target in
  `WATCH_SIMULATOR_TESTS`, so its tests run in the watch simulator and build for watch devices.
  `just watch-smoke` runs a test inside the launched app, which proves it installs and starts.
  On a device the watch app's profile is picked separately from the iPhone app's and passed as
  `--define=watch_signing_profile=app|wildcard`, since an iPhone app with a capability gets its own
  profile while a watch app with none usually gets the team's wildcard. `just phone-provision`
  names the watch app's profile, or says how to make one, and `just phone-install` stops before
  building when there is none.
- **On an iPhone**: `just phone-provision` once per new iPhone (Developer Mode on, the Mac trusted),
  then `just phone-install` (debug, with the debug drawer) or `just phone-install-release`. A device
  build (`--config=device`) signs with a development profile that Xcode's automatic signing makes or
  reuses. That's "iOS Team Provisioning Profile: <bundle id>", or the team's wildcard "iOS Team
  Provisioning Profile: *" when the team already has one and the app needs no capability.
  `tools/iphone/signing-profile.sh` finds the one that holds the iPhone, and the install recipes
  pass it as `--define=signing_profile=app|wildcard`. Keep `bundle_id` in
  `Apps/MigraineTracker/BUILD.bazel` and `PHONE_BUNDLE_ID` in the justfile in step. The template's
  `com.example.<name>` installs under the wildcard profile. Before adding a capability (push,
  iCloud, App Groups), which needs an App ID of its own, change both to a reverse-DNS prefix you
  own. The team comes from
  `DEVELOPMENT_TEAM` in the environment, else from the Apple Development certificate Xcode puts in
  the Keychain once you sign in (Settings > Accounts). No team ID, certificate or profile is
  committed. A locked iPhone is waited for (`PHONE_UNLOCK_WAIT`, 1800 seconds), and a newer install
  ends an earlier one's wait; `tools/iphone/iphone_test.py` pins this against stand-in tools.
- **TestFlight**: `just testflight` ships a build. fastlane (`fastlane/Fastfile`, pinned in the
  Gemfile, its gems in `vendor/bundle`) makes or downloads the Apple Distribution certificate and
  an App Store profile for each bundle, named `<bundle id> AppStore`. Bazel builds with
  `--config=release --config=device --define=signing_profile=appstore`, which picks those profiles
  and each bundle's `Distribution.entitlements`. fastlane then uploads the build, gives it to the
  external group Testers (made with a public link when missing) and submits it for Beta App Review.
  Before the build, `tools/testflight/check-cloudkit-schema.py` exports the container's Development
  and Production schemas with `xcrun cktool` and stops when Production lacks a record type, field
  or index Development has, saying to deploy the schema in the CloudKit Console. It reads the
  management token from `HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN` or the Keychain (`just
  cloudkit-token`) and skips with one line when there is none.
  The version is set once, in `Apps/MigraineTracker`'s `apple_bundle_version`; each upload's build
  number comes from `tools/testflight/build-number.sh` through `--embed_label`, and every other
  build is build 1. The App Store Connect API key and the review contact live in the login
  Keychain (`just asc-key`, `just beta-contact`), never in the repo; each script reads the
  environment variable named by the Keychain service first (`headfront-asc-key-id` is
  `HEADFRONT_ASC_KEY_ID`), which is how CI hands them over. A tag, `testflight/<build>`, marks
  each upload, and the next changelog starts from it. That changelog is TestFlight's What to
  Test (`tools/testflight/changelog.py`): one line per item, grouped under New, Improved and
  Fixed, taken from a `Tester:` trailer in the item's commits (Git, below), with the work testers
  don't see gathered in one "Behind the scenes" line. CI shows the same text in the job summary. CI (`.github/workflows/deploy.yml`) runs
  this after `just test` on every push to main with the repository's secrets (`just ci-secrets`). It imports the
  team's one Apple Distribution certificate into a keychain made for the run, makes no new one,
  and pushes the tag. The privacy
  policy is `docs/privacy/index.html`; change it with any change to what the app sends.
- **Accessibility**: every control has an `accessibilityLabel`; an image that only decorates is
  `accessibilityHidden(true)`; rows that read as one item combine (`.accessibilityElement(children:
  .combine)`); animations respect `accessibilityReduceMotion`; sizes that should grow with text use
  `@ScaledMetric`. `just lint` runs a11y-check over the views.
- **Confirming a save**: every save, edit, removal or pick says it is done where the person made it,
  with DesignSystem's `SavedNote`, once the save has ended and until their next action there or until
  they leave. A failure says so in the same place, in words in `Color.signal`. The screen has
  VoiceOver say either through `AnnouncementService`, which it resolves and hands to its child views.
  Neither needs a tap to put away, and a screen confirms one thing at a time.
- **Design tokens**: colors, fonts, spacing and radii come from `DesignSystem` (`Color.ink`,
  `Font.titleBold`, `Spacing.medium`, `Radius.card`), each with light and dark values and a Dynamic
  Type text style, never a literal in a view; buttons take its styles (`.buttonStyle(.primary)`),
  and a unit of a screen its `Card`.
- `just lint` (SwiftLint, `--strict`, `.swiftlint.yml` plus `.swiftlint-tests.yml` for tests) must
  pass; fix the code rather than disable a rule inline.

## Optional features

A feature may ship off, for people to turn on under "Try new features" in Settings, when it is a
major one the owner wants to try before it is for everyone. Most changes don't need this: a fix, a
clearer screen or a small addition ships to everyone. Keep few at a time, as each one is a second
path to test and to draw. Once the owner decides, remove the flag and the path that lost in the same
change: its case, its words, its snapshots, and the tests of the old path.

To add one:

1. A case in `OptionalFeature` (`Sources/OptionalFeatures`), with a raw value that never changes, and
   its title, summary and standing. Settings lists it from there.
2. The screen that holds it takes the features as a value, `Set<OptionalFeature>`, empty by default,
   and `RootView` hands it `turnedOn` each time it shows. With the set empty the screen looks and works
   as it did, so its existing tests and snapshots don't change.
3. Tests of the screen with the feature on, and the row in the Settings tests.

The picks stay on the device. Don't track, log or send them. A flag the owner sets from outside the
device is a remote one, read through ExperimentationService as `FeatureFlag.remoteLogLevel` is.

## Building blocks

The owner's own libraries come first under "Don't reinvent the wheel" (House rules), before
hand-written code or a third-party package for the same job. Each session starts with the list of
them, found on GitHub by a SessionStart hook (`scripts/building_blocks.py`), with each one's
products and status; check it before writing anything general (a data structure, a client, a state
store, an analytics or flag layer). `docs/agents/building-blocks.md` says how a library is found and
how to depend on one.
Every project leans on DependencyInjection and Afluent (Seams and composition) and SwiftPRNG (seeded
tests).
DebugDrawer holds an app's debug-only tools, as plugins.

Their conventions carry over: value types, typed errors, tests with Swift Testing.

## Workflow

### Adding a feature

A feature is done when it has all of these. Copy what its sibling features in the module already
have.

1. **Code and docs.** The implementation, with doc comments per "Docs" below, and the module's file in
   `docs/agents/modules/` brought up to date. A new module gets a line in Layout and a
   row in `scripts/modules.py`, then `just modules`, the README's module table and the umbrella
   DocC catalog's topic list (``` ``/Module`` ```: a link to another module needs the slash).
2. **Tests** in `Tests/<Module>Tests`:
   - hand-worked cases;
   - edge cases: empty input, one element, the boundaries of every range;
   - every error the code throws, each from the input that causes it;
   - a property test against a naive reference (`swift-property-based`).
   - for a service or pure logic (not a screen module in `IOS_MODULES`): planted bugs in
     `scripts/mutants/<Module>.py` for the new code, then `just mutate <Module>` once, when the
     item is otherwise done rather than after each round of fixes: every mutant caught, or a note
     in the spec on why a survivor is equivalent. A new module gets a spec of its own, copied from
     `BarometerService.py`. Each mutant is a Bazel test that runs the spec's `TESTS`, simulator
     targets included, so a mutant in code under `#if canImport(UIKit)` is caught there. Commit
     `scripts/mutants/<Module>.pins.json`, the tests that caught each mutant: a later run reruns a
     mutant only when what its tests are built from changed, and then only those tests.
     Screen modules plant none: their view and snapshot tests pin them, and a simulator-only
     target's mutants are never cached (PT-174), so every run would rebuild and rerun them all.
     A subagent never runs `just mutate` or a suite of more than a few minutes: it writes the spec
     and hands back, and the main session runs them.
3. **A README example**, if the feature changes how the package is introduced, copied verbatim
   into `Tests/MigraineTrackerTests`.

Watch for these:

- A closure inside `#expect` nested in another closure can run the wrong body, or crash the
  Linux compiler. Put the body in a nested `func`.
- Hoist literals to typed `let`s rather than writing them inline in `#expect`.
- Iterate dictionary keys sorted wherever order is visible.

### What to run

| Change | Run |
|---|---|
| Any library code | `bazel test` for every target in `bazel query 'rdeps(//Tests/..., //Sources/X)'` but the live tests (`LIVE_TESTS`), then `just test-release`; `just live-test` when a live test's code changed |
| `scripts/modules.py` | `just modules`, `just test` |
| A view, or anything a view draws with | `just test` (lint, view and snapshot tests); `just record-snapshots` if it should look different, then review the images |
| `tools/iphone/`, signing, or the phone recipes | `bazel test //tools/iphone:iphone_test`, then `just phone-install` on a connected iPhone |
| `Apps/`, or how screens connect | `just smoke`
| `Apps/MigraineTrackerWatch`, or a service it uses | `just watch-smoke`, and `bazel test` the service's `<Target>WatchSimulator` and `<Target>WatchDevice` |
| Code under `#if os(watchOS)`, `os(tvOS)` or `os(visionOS)`, or `tools/apple_simulator` | `bazel test` the target's `<Target><Stem>Simulator` and `<Target><Stem>Device` (`WATCH_SIMULATOR_TESTS`, `TVOS_SIMULATOR_TESTS`, `VISIONOS_SIMULATOR_TESTS`) |

### Pushing

Push finished work to `main` yourself; don't wait to be asked, and never end a task with
finished commits unpushed. Push once per batch: when the work the owner gave you is done (the
whole request, or Ready is empty when working the backlog), push everything it produced together.
Verify the committed state in a new worktree first: `just test`, then `just test-release`. CI
doesn't run the optimized tests, so this is where they run. A new worktree has an empty action cache, so every result there comes from
BuildBuddy or is run and uploaded; one reused from an older worktree's cache never reaches CI, which
then runs that test itself.

Every push to main is tested and deployed to TestFlight by `.github/workflows/deploy.yml`: `just
test`, then `just testflight`. An item is done only once the deploy run for
its pushed commit passed. Find it with `gh run list --workflow deploy.yml --commit <sha>` and
follow it with `gh run watch <run id> --exit-status`. When it fails, read the log (`gh run view
<run id> --log-failed`, and the `testlogs` artifact for a test), fix the cause, push again and
watch the new run; the item stays open until one passes.

## House rules

### Code (*default*)

- **Declarative and composable.** Describe what a value is, not the steps that build it. Prefer
  small types and functions that compose (modifiers returning a new value, result builders,
  protocol extensions) over flags, configuration objects and long imperative bodies. A caller
  should be able to read an expression top to bottom and know the result.
- **Don't reinvent the wheel.** If the Swift ecosystem already has it, use it. Before writing a
  data structure, algorithm, parser, concurrency primitive or test tool, look in this order:
  1. The owner's libraries (Building blocks above).
  2. Apple: the standard library and Foundation, then Apple's open-source packages
     (swift-collections, swift-algorithms, swift-async-algorithms, swift-log, swift-nio, …), then
     the platform frameworks where every target, Linux included, has them.
  3. Well-maintained community packages (Mockable and swift-property-based are already the
     picks for mocks and property tests).

  Write it yourself only when nothing fits: the package can't support the platforms, can't meet
  a measured performance need, or would pull in far more than the job needs. Say which package
  was rejected and why in the commit message.
- Public types are value types by default. Use a reference type (a class or an actor) where callers
  need reference semantics: identity, state they share, or a lifetime to manage (a subscription
  that cancels when released). Mutation returns a new value or is a clearly named `mutating`
  method; no shared mutable state reached through globals.
- Use the standard library's `Atomic`/`Mutex` or swift-atomics for shared state. No hand-rolled
  atomics.
- Names come from established libraries or the literature, familiar programmer terms first.
  Never invent names. No synonym typealiases; one name per concept. Spell names out.
- Delete unused API rather than keeping it.
- Small files, one main type each. Vocabulary a body needs goes in a `fileprivate` extension on
  the type it describes (`extension User { fileprivate func matches(_ term: String) -> Bool }`),
  so the body reads as a sentence.
- No hooks or SPI added only for tests.
- Underscored Swift features (`@_spi`, `_modify`, `@_effects`, `@_exported`) are fine where they
  help. Apple private API is not (undocumented symbols, private selectors or frameworks, anything
  App Review rejects).

### Seams and composition (*default*)

How code that reaches past the process is split: networks, disks, clocks, other services. A pure
library with none of that can skip this section.

- **Layers with one job each.** A transport (HTTP, a file) knows nothing of the domain. A service
  built on it speaks one API. Persistence and features build on services. A module depends only
  on layers below it. Where two modules' models meet, an adapter in the module that imports both
  translates between them, rather than one importing the other. A few lines duplicated across
  modules cost less than coupling them; say so in a comment where it happens.
- **A protocol at every seam.** Anything a test must replace is a protocol marked `@Mockable`.
  Its production conformer is internal and takes the protocol's name with a leading underscore
  (`_SearchService`), so autocomplete offers the protocol. Beside it, a `Factory` on `Container`
  (DependencyInjection) returns it as the protocol, scoped on purpose: `.cached` for one instance
  that holds state, `.shared` for one instance while anyone holds it, unique otherwise. Callers
  resolve it with `@Injected`, `@LazyInjected` or `@ConstructorInjected`, never by naming the
  conformer.
- **The executable is the composition root.** Modules ship working defaults (an in-memory store);
  the executable registers what production swaps in (the store on disk) at startup.
- **Async work is a pipeline of values.** With Afluent, a call returns a lazy unit of work
  (`DeferredTask`) built from operators (`flatMap`, `tryMap`, `decode`, `handleEvents`,
  `tryCatch`, and `shareFromCache` so identical simultaneous requests make one call). Nothing runs
  until `execute()`, so callers compose, retry and cancel it freely.
- **Time is a dependency.** Code that waits, debounces or times out takes a clock registered on
  `Container` (`AnyClock<Duration>`), never an inline `Task.sleep` or `ContinuousClock()`. Tests
  register a `TestClock` (swift-clocks) and advance it.
- **State is an enum of what can be true.** A screen, a response or a load is an enum with a case
  per state (`prompt`, `loading`, `results([User])`, `noResults(String)`, `failed`), mapped once
  from the outcome, not optionals and flags that can disagree.
- **Isolation states its reason.** Mutable state reached from async callers lives in an actor, or
  behind `Mutex` where the hops would cost too much; a comment says which and when to switch.
- **Literals checked at compile time.** A literal URL is `#URL("…")` (the URL macro), not
  `URL(string:)!`. A force unwrap or trap that remains has a comment proving it can't fire and
  why a crash beats a thrown error no caller could handle.
- **Logging.** A type that logs has one `private static let logger`: swift-log's
  `Logger(label: "<module>.<Type>")`, or `os.Logger(subsystem:category:)` in Apple-only code,
  keeping user data private. Levels: `debug` a path taken, `info` a notable event, `notice` a
  degraded result (cached data served), `error` a failure; cancellation is not a failure. Tests
  don't pin logs. Any entry may go to Axiom while the person shares (RemoteLogging), so a message
  says what the code did, never what the person logged, answered or kept, nor anything of their
  health, place, calendar, medications, triggers, hunches or risk. One that must say so goes
  through a second `private static let onDeviceLogger` in the category `"OnDevice"`, which
  RemoteLogging never sends, its message starting with the type's name.

### Tests (*default*)

- Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`). Never XCTest.
- Each test is self-contained and portable: no assertion or setup helpers, not DRY; a test
  copied to another file still works. Shared fixture data in `MigraineTrackerTestSupport` is tolerated;
  shared assertions are not.
- Test names state the rule they pin ("An empty name throws EmptyName").
- **Sociable.** A test runs the real code under test and its real collaborators wherever they are
  fast and deterministic, and mocks only the seams that reach out (network, disk, clock) or that
  it must steer. Inside `withTestContainer { }`, `Container.x.useProduction()` resolves the real
  subject; its seams get mocks.
- **Shape.** Arrange; then act on `sut`; then assert, with a blank line between. Name the values
  `expected…` and `actual`. Where the call itself is the rule, `verify(mock)` pins it:
  `.called(.once)`, or `.called(.never)` for one that must not happen.
- **Deterministic concurrency.** Never sleep to let something happen. Order concurrent work with
  gates the test opens (a stub that awaits a `SingleValueSubject` the test sends) and advance a
  `TestClock`. When the order of nonisolated work matters, give each test its own serial executor
  (Afluent): `let executor: QueueExecutor = .queue(label: "<test>")`, run the body under
  `withTaskExecutorPreference(executor) { … }`, and start each reader with
  `Task(executorPreference: executor) { … }`. That holds the order only while the suite, the test
  and the reader closures are nonisolated (an actor, `@MainActor` included, beats the preference)
  and nothing suspends between a reader's gate and its read. `QueueExecutor` needs Dispatch, so
  such tests sit under `#if canImport(Dispatch)`. swift-concurrency-extras'
  `withMainSerialExecutor` swaps a process-wide hook, so it is safe only while each test target runs
  in a process of its own, as Bazel runs them, and its suites one at a time, as the simulator targets
  run theirs (`SERIAL_SUITES_ENV`); suites running side by side would swap it under each other.
  A suite that awaits carries `.timeLimit(.minutes(1))`, so a hang fails rather than stalls.
- **Unhappy paths.** Every failure a seam can produce (a timeout, no network, a malformed
  response, a missing resource) has a test of what the caller sees.
- Tests may call underscored and `package` API.
- Test doubles come from [Mockable](https://github.com/Kolos65/Mockable): mark the protocol at the
  seam `@Mockable` and use the generated `Mock<Protocol>` (`given`, `when`, `verify`), registered
  in the test's `withTestContainer { }`, never a hand-written double. Mocks exist only in debug
  builds, so a `PerformanceTests` target never uses one.
- Property tests use swift-property-based (`import PropertyBased`, `propertyCheck`).
- Randomized tests are seeded so a failure reproduces from its seed alone: a SwiftPRNG generator
  drawn through its platform-stable `uniform(in:)`, `integer(in:)` and `bernoulli(_:)`, never the
  standard library's `random(in:using:)`, whose answers may change between Swift releases.

### Docs (*default*)

- Describe the current API. No history ("previously", "renamed"), design debates, comparisons
  with other libraries, or benchmark numbers in doc comments or READMEs. Complexity bounds are
  fine.
- Doc comments: a one-line summary, then parameters, return value, complexity, and what traps or
  throws.
- `//` comments say why, where the code makes a choice a reader would question: the data
  structure, an actor over a `Mutex`, deliberate duplication, a force unwrap, the package rejected
  and when it would become the right one. Doc comments describe the API; these record decisions. A
  comment that restates the code is deleted.
- The README's examples are tests (`Tests/MigraineTrackerTests`).
- The README is the front page: what the project is, how to install or run it, one short example,
  and links. Everything else (guides, every option, reference) goes in the DocC catalogs, which
  the README links to. A section that grows past a screen moves out there.
- Run prose docs (READMEs, DocC articles, doc comments, this file and `docs/agents/`) through the
  `humanizer` skill (`/humanizer`) before committing them; not code, `//` comments, commit
  messages or backlog items.

### Git (*default*)

- Commit message style: `[main] - <summary>`.
- The agent that commits a change a tester can see writes its line for TestFlight's What to Test
  in that commit, as a trailer beside `Co-Authored-By:`, in plain words a tester understands:
  `Tester: New: Adding a past migraine takes one tap, with Undo.` (or `Improved:`, `Fixed:`).
  Work testers never see (CI, signing, tests, logging plumbing) gets `Tester: none`. An item with
  several commits needs the line only in its last; the newest one wins. Without a trailer the
  item falls back to its subject's first sentence, and to "Behind the scenes" when it touches
  only the build, tests, CI or docs for agents.
- One commit per finished feature or fix, after its suites pass.
- Never file bugs with third-party projects; record them locally.

## API conventions (*default*)

### Errors

- **Everything that can fail throws** a typed, payload-free error from its one spelling
  (`Greeting(name:)` throws `EmptyName`). There are no second throwing spellings, no nil-returning
  variants and no traps that can fire at run time; `try?` gives `nil`. Spellings that trap, each
  with a throwing twin, suit only a benchmarked library whose API runs in its callers' hot loops
  (graphs, collections, numeric kernels), which the project template renders with
  `--performance`; its README says when that fits. Anywhere else, and wherever input comes from
  users, the network or files, keep throwing: a caller can ignore an error, but not a crash.
- **Invariant-breaking mutations throw on the plain spelling** and change nothing, with one typed
  error per invariant whose cases make a single `catch` exhaustive.
- **Queries whose failure is the answer return a witness** (`findCycle() -> Cycle?`), not an
  error.

### Shapes

- Results are dedicated types, not tuples.
- Lazy views end in `View`; the materialized form drops the suffix.
- Materializing operations are static factories on a target the caller picks.
