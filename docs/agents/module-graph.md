# Changing the module graph

How to add each kind of target or package to `scripts/modules.py`. After any change:
`just modules` and `just test`.

## Modules and test targets

- Add a module: a row in `MODULES` (name, group, description, dependencies), then `just modules`.
- Add a test target: a row in `TEST_TARGETS`. A target with a `Performance/` directory of Swift
  sources must be listed in `PERFORMANCE_TESTS`, and the reverse.
  `just mutate` runs such a target's debug tests alone and names the timed bundle it skipped, since
  the timed tests run through SwiftPM, which this project doesn't have.
- Run a test target in the iOS simulator as well (the tests of a module every platform builds that
  holds code under `#if canImport(UIKit)`, or tests under `#if os(iOS)` that reach the real
  Keychain, which `tools/test_host`'s simulator entitlements let in and a Mac test binary can't):
  its name in `SIMULATOR_TESTS`, then `just modules`. It
  keeps its run on the Mac and Linux, and gains
  `//Tests/<Target>:<Target>Simulator`, an `ios_unit_test` of the same tests inside
  `tools/test_host`, which `just test` runs on a Mac and Linux skips. Every iOS simulator test
  takes `tools/test_host:runner` (`tools/apple_simulator`'s rule), so `--test_filter` picks Swift
  Testing's tests by `Suite`, `Suite/test()` or `Module.Suite/test()`, and a `-` entry skips one.
  The runner's simulator is `.bazelrc`'s `--ios_simulator_device` on `--ios_simulator_version`
  (else the runtime of Xcode's iOS SDK). A project whose `.bazelrc` has no
  `--ios_simulator_device` sets `device_type` on the runner in `tools/test_host/BUILD.bazel`
  instead (`device_type = "iPhone 16 Pro"`, any name `xcrun simctl list devicetypes` prints);
  without either, analysis of `//tools/test_host:runner` and of every simulator test fails.
  `device_type` wins over the flag when both are set.
  Its UIKit tests sit under
  `#if canImport(UIKit)`, and its exit tests under `#if !os(iOS)`, as iOS has none. At least one
  test must run on the Mac, since Bazel's runner fails a run of none; a target whose Mac tests are
  Apple's alone goes in `APPLE_ONLY_TESTS` too. A target that depends on an iOS module or a Bazel
  label runs in the simulator alone already, so it isn't listed. A target in `PERFORMANCE_TESTS`
  too takes only its debug tests into the simulator; its `Performance/` tests stay on the Mac and
  Linux. A target that runs in the simulator alone can't be in `PERFORMANCE_TESTS`.
  `just mutate` runs a spec's simulator targets too (`scripts/mutate.py`).
- Narrow a `SIMULATOR_TESTS` target's simulator run to the tests that need it (those of its UIKit
  or `#if os(iOS)` code, or of the Keychain): the files, each in `Tests/<Target>/`, under its name
  in `SIMULATOR_TEST_SOURCES`, then `just modules`. The simulator library takes those files alone,
  so each must compile without the target's others; the Mac still runs every file. Leave a target
  out of `SIMULATOR_TESTS` altogether when no test of it reaches code only the iOS simulator
  builds, or a watchOS simulator run (`WATCH_SIMULATOR_TESTS`) already reaches the same branch.
- Give a test target an environment variable under `bazel test` (an integration test that runs
  only when `TEST_DATABASE_URL` is set, say): its name and the variables in `TEST_ENVIRONMENT`
  (`{"<Target>Tests": ["TEST_DATABASE_URL"]}`), then `just modules`. Bazel strips the test
  environment; the generator writes the names as `env_inherit` on that target's `swift_test`, its
  Performance one and its simulator `ios_unit_test`, so only those targets see the variable and
  only their cached results depend on it. Not `--test_env` in `.bazelrc`, which hands it to every
  test. `check()` refuses a name that isn't a test
  target.
- Add a live test, one that reaches a real service and skips itself without a credential: a row
  in `TEST_TARGETS`, its name in `LIVE_TESTS`, the credential's variable in `TEST_ENVIRONMENT`, and
  a `TEST_SIZES` entry if a network round trip can take it past 60 s, then `just modules`. Its
  `swift_test` gets `LIVE_TEST_TAGS` (`manual`, `requires-network`, `external`, `no-remote`,
  `no-cache`), so `bazel test //...` never runs it and no cache, remote or on disk, keeps its
  result. `just live-test` runs every live test by name, reading the credential from the shell
  through `env_inherit` (`<VARIABLE>=… just live-test`); `--test_env` would change the
  configuration, which .bazelrc refuses to discard the analysis cache for. Its library still
  builds under `bazel build //...`, so a change that breaks it fails there. `tools/live_tests.bzl`
  tells Xcode's "All tests" scheme to leave it out. Gate the live suite on the credential with
  `.enabled(if: ProcessInfo.processInfo.environment["<VARIABLE>"]?.isEmpty == false)`, so a run
  without it, or with it set but empty, is skipped rather than failed. Give the target at least
  one test that runs offline too (the request a call builds, say): rules_swift's runner fails a
  run in which no test ran ("No tests were discovered"), so a target whose tests are all skipped
  fails without the credential. Never compare the credential in an assertion, where a failure
  would print it. `check()` refuses a name that isn't a test target, and a live test in
  `PERFORMANCE_TESTS` or in any simulator table (`SIMULATOR_TESTS`, `WATCH_SIMULATOR_TESTS`,
  `TVOS_SIMULATOR_TESTS`, `VISIONOS_SIMULATOR_TESTS`) or that runs in the simulator alone.
  `just mutate` refuses a spec whose `TESTS` names a live test, since each mutant would call the
  service again: list the module's offline test targets there.
- Compile a target with a Swift language feature (`@_extern(c)` needs `Extern` on Swift 6.4): the
  module or test target's name and the features in `EXPERIMENTAL_FEATURES` or `UPCOMING_FEATURES`
  (`{"<Module>": ["Extern"]}`), then `just modules`. Bazel gets the matching
  `-enable-experimental-feature` or `-enable-upcoming-feature` in the target's `copts`. A test
  target's speed-reliant target takes its features. Only the target named compiles with them, so a module that uses one in its
  implementation alone asks nothing of its dependents. `check()` refuses a name that isn't a module
  or test target, and a feature listed twice or under both tables. A release compiler refuses an
  experimental feature that isn't available in production, so build with Xcode's toolchain after
  adding one.
- Add an executable: a row in `EXECUTABLES` (name, description, dependencies). It holds only
  `@main`; its code lives in a module, where tests reach it.
- Run an executable from a test (one that starts a child process, sends it a signal and reads its
  output): the test target's name and the executables in `TEST_EXECUTABLES`
  (`{"<Target>Tests": ["<Executable>"]}`), then `just modules`. Bazel puts each in the target's
  swift_test runfiles (`data`) and sets a variable named after it to its path there (`env`). A mutant's
  target passes the variable on, and the child inherits the mutant's switch, so `just mutate`
  reaches the code it runs.
  `check()` refuses a name that isn't a test target or an executable, and a simulator-only target.
- Let a test read this repository's own Swift sources (an architecture or lint-style test) or DocC
  pages (one that compares a page with the code it documents): the test target's name in
  `SOURCE_READING_TESTS`, then `just modules`. Bazel puts the Swift files of every module, compiler
  plugin, executable and test target (`Performance/` included) and of the test-support module in its
  `swift_test`'s runfiles (`data`), with the Markdown pages of the modules' and executables' `.docc`
  catalogs (nested folders included), at their paths from the root, and runs the test in that root.
  An edit to any of them reruns the test. `Tests/CompileFailures` stays out: its fixtures break on
  purpose.
  `MODULE.bazel` is there too. Find the root by walking up to it from `#filePath`, which is relative
  to that root.
  The generated Xcode project works the same way. Its schemes name the checkout in
  `BUILD_WORKSPACE_DIRECTORY`, and `just modules` links `tools/run_from_workspace.c` into the target's
  Xcode bundle, which moves to that directory before the tests start.
  The files in the runfiles are symbolic links, so an enumeration that keeps only regular files
  finds none: assert that the test read a file it knows. A target's `Performance/` tests don't get
  the sources.
  Under `just mutate` the test reads the mutated module with its mutants written into it.
  `check()` refuses a name that isn't a test target, and a simulator-only target.
- Add an example module (a demo app's views, a sample server's routes): a row in `MODULES` and its
  name in `EXAMPLE_MODULES`, then `just modules`. It builds and tests like any module, but has no
  library product, umbrella import or DocC archive, so neither it nor its dependencies ship. Only
  executables, test targets and other example modules may depend on it (`check()` enforces it).
- Offer a module on its own but not through `import MigraineTracker` (a test-support back end, such as
  an in-memory store adopters use in their tests): its name in `NON_UMBRELLA_MODULES` too, then
  `just modules`. It keeps its library product and DocC archive; only the umbrella leaves it out.
  The umbrella catalog's topic list is hand-written: list it there under a heading of its own, not
  among the production modules.
- A library module that imports Swift Testing (a helper adopters add to their test targets: a
  custom `Trait`, an assertion that records an `Issue`): its name in `TESTING_MODULES` and
  `NON_UMBRELLA_MODULES` too, then `just modules`. Bazel finds Testing only on the developer search
  paths, which rules_swift gives testonly targets alone; the generator gives them to its
  `swift_library` and its docs' symbol graph. A module that depends on it must be listed too, and no
  executable may (`check()` enforces both).
- Give a package that adopters import from test targets alone (assertions, architecture rules) an
  umbrella over modules that import Swift Testing: the project's own name in `TESTING_MODULES`
  beside theirs, then `just modules`. They stay out of `NON_UMBRELLA_MODULES`, and
  `import MigraineTracker` then needs Testing itself.

## Packages

- Add an external package: a row in `PACKAGES`, its `swiftpkg_<identity>` repository in
  `MODULE.bazel`'s `use_repo`, then `just modules` and `just resolve`.
- Choose which of a package's traits to build with (to drop a command-line tool it turns on by
  default, say): its identity and the traits in `PACKAGE_TRAITS` (`{"swift-example": []}`), then
  `just modules` and `just resolve`. `swift/Package.swift` gets
  `traits: [...]`, which replaces the package's default traits, so an empty list turns them all
  off; add `"default"` to keep them beside others. `check()` refuses an identity that isn't in
  `PACKAGES`.
- Generate mocks: uncomment the Mockable row in `PACKAGES`, add `mockable/Mockable` to the
  module that declares the protocol and to its test target, add `swiftpkg_mockable` to
  `use_repo`, then `just modules` and `just resolve`. The generator defines `MOCKING` for that
  module in debug builds only.
- A package whose main module takes the project's name (`import MigraineTracker` is the library
  itself) lists it in `MODULES`; the generator then writes no umbrella.
- A package only Apple platforms build (Objective-C, a wrapper of an Apple framework) goes in
  `APPLE_ONLY_PACKAGES` too. Bazel links its products on Apple platforms only, so the targets
  still build on Linux, and the code that uses them sits under `#if canImport(...)`.
