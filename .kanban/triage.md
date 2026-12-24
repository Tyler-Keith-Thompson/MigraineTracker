# MigraineTracker: triage charter

## What it is
An iPhone app (SwiftUI, from the owner's project template) for people whose migraines follow
changes in barometric pressure, starting with the owner's father and wife. It records the pressure
where the person is, keeps a long history, lets them log a migraine with one tap, and trains an
on-device model on their own history to warn them before one is likely. Since 2026-12-17 it covers
weather-related pain of any kind the person logs (headache, joint pain, back pain, or one they name),
migraine first, each kind learned on its own; the name stays Headfront. Above all it is easy to read
and use: big buttons, large text, dark mode.

## In scope
- Recording barometric pressure at the person's location, from the iPhone's barometer and location
  and from national weather sources (US first), and keeping a long local history of it.
- Logging migraines and other kinds of pain (start, end, how bad, the kind) with large, one-tap
  controls, the person's main kind one tap away.
- An on-device model that learns from the person's pressure history and migraine log, and the
  predictions and alerts it produces.
- A histogram of the history and a map of the pressure around the person.
- Accessibility and legibility: Dynamic Type up to the largest sizes, VoiceOver, light and dark
  mode, high contrast.
- Other iPhone sensors and weather data where they help the prediction (temperature, humidity,
  altitude), and other countries when their data is readily available.
- The template's build, test, lint and snapshot machinery as the project uses it.

## Not in scope
- N1. Server-side storage or accounts of our own. The history and the model stay on the device;
  a backend of our own is a scope change for the owner to make.
- N2. Training or inference in the cloud, or sending health data to a third-party model service.
  The owner asked for a model that trains itself locally.
- N3. Medical advice, diagnosis, or medication dosing. The app reports pressure and the person's own
  pattern; it never tells anyone how to treat a migraine.
- N4. Android, web, or desktop apps. The owner asked for an iPhone app.
- N5. Tracking other conditions or general health journaling beyond what predicts a migraine.
- N6. Ads, or anything that sells or shares the data. Usage analytics only with the person's
  explicit opt-in, off until they turn it on, and never carrying health data (owner, 2026-12-20,
  MT-80).
- N7. Small, dense, or gesture-only controls. Every action has a big, labelled button.

## Rules a request must fit
- Licensed GPL-3.0 with an App Store exception (D13): a dependency must be permissively licensed
  (MIT, BSD, Apache-2.0 or similar), since GPL code of others can't take the exception.
- Weather sources must be free to use for this purpose without the user paying; a source that
  needs a key we can't ship is a question for the owner.
- Every screen works at the largest accessibility text size and in dark mode, with snapshot tests
  for both (AGENTS.md, App).
- Services hold no UI and sit behind `@Mockable` protocols; time, location, sensors and network are
  seams tests replace (AGENTS.md, Seams and composition).
- Location and sensor use asks permission with a plain explanation, and the app still works
  (manual or weather-only data) when it is refused.
- The prediction is reproducible in tests: a fixed history and seed gives a fixed answer.
- Health data (pressure readings, their locations, migraines, the model) is sealed at rest with
  AES-256-GCM under a data key, and that key is kept only wrapped by post-quantum hybrid
  public-key crypto: HPKE with X-Wing (ML-KEM-768 + X25519). Network traffic requires TLS 1.3, whose
  hybrid key exchange (X25519MLKEM768) iOS offers by default. No plaintext health data leaves the
  device, and no log line carries a health value.

## Belongs elsewhere
- A bug or gap in the project template's machinery (Bazel, the justfile, lint, the generator) →
  ProjectTemplate (github.com/Tyler-Keith-Thompson/ProjectTemplate).
- A bug in one of the owner's libraries the app uses (DependencyInjection, Afluent, DebugDrawer,
  SwiftPRNG) → that library's own project.

## Kinds, labels and Ready
- feature: something a person using the app can do or see that they couldn't before.
- bug: the app does the wrong thing, or a test that should pass fails.
- friction: build, test, or tooling trouble an agent hit while working here.
- docs: README, AGENTS.md, DocC, or `docs/agents/` changes alone.
- An item is Ready when it says what to build, why, and has acceptance criteria a test or command
  can show.

## Evidence
The app reports under the name Headfront, not MigraineTracker. Sentry, Axiom and PostHog receive
data only while the person shares how they use the app (Settings, Help improve Headfront; off until
they turn it on), so finding nothing there proves nothing. The watch app has no consent switch and
reports to none of them itself.
- Sentry (Sentry MCP): organization `mergeward`, project `headfront` (`SENTRY_PROJECT` in the
  justfile). Crashes, and the debug drawer's test errors, with the stack and threads, the release
  as `<bundle id>@<version>+<build>`, the environment (debug or release), the system's version and
  the device family. No breadcrumbs, user, message, tags or extra (CrashReporting's EventScrubber).
  Symbols come from `just sentry-upload-dsyms` after a release install.
- Axiom (Axiom MCP): dataset `headfront-logs` by default (`Apps/MigraineTracker/AppRemoteLogging.swift`;
  a build can name another with `--define=axiom_dataset`). The app's own log entries at notice
  level and above: `_time`, level, subsystem (the module), category, message, the app's version,
  the system's version and the device family. A value not logged as public shows as `<private>`.
  A build made without the Axiom token sends nothing.
- PostHog (PostHog MCP): the US host (`us.i.posthog.com`) and the project whose public token is
  `postHogProjectToken` in `Apps/MigraineTracker/MigraineTrackerApp.swift`. Sessions, screens
  viewed (`$screen`: Home, History, Insights, Settings, Onboarding) and the events in
  `Sources/UsageAnalytics`: `onboarding_ended` (finished or skipped), `pressure_unit_picked`,
  `temperature_unit_picked`, `quiet_hours_picked` (no times), `sync_switched` and
  `data_use_switched` (calendar, health or medications, on or off). Each event carries `$lib`
  `headfront-traffluent` and an anonymous ID that opting out forgets, with GeoIP off.
- None of the three is sent the pain log, triggers, hunches, pressure readings, location, Health
  data, medications or risk. That covers these services only: the rough location goes to Open-Meteo
  for the weather (D3), and sealed records sync through the person's own iCloud (D8).
- BuildBuddy (BuildBuddy MCP): build and test results of CI (every push to main, tagged
  `ROLE=CI` with the commit) and of local builds on a Mac holding the key (`tools/bazel`,
  `tools/buildbuddy.bazelrc`). Use it for a failing build or test, not for the app's behaviour.

## Decisions
- D1. Where data comes from (revised by the owner, 2026-12-16) → two series, both kept, each marked
  by its source, each with its own chart and each feeding the model. (1) The weather source's
  hourly sea-level pressure at the person's coarse location (NOAA's models in the US, D3): weather
  fronts, comparable across elevations, every hour even while the app is closed; the trend and
  Home's main figure read it. (2) The iPhone barometer's station pressure: what the person's body
  is exposed to right where they are, including altitude changes (about 1 hPa per 8 m: stairs,
  elevators, driving, trips into the mountains), recorded while the app is open. Whether
  migraines follow fronts, local or altitude changes, or both is for the person's own data to
  show. Rejected: either series alone.
- D2. Where the model runs → on the device, trained from the person's own data. Nothing leaves the
  phone for training.
- D3. Weather source (MT-15) → Open-Meteo: free with no key or account, hourly surface and
  sea-level pressure for current conditions, history (its archive) and forecast, worldwide, so
  other countries come for free. Its free tier is for non-commercial use, which a free app is;
  selling the app means revisiting this. Rejected: NOAA/NWS as the main source (US-only, pressure
  only from station observations, none in its forecast), and Apple WeatherKit (quota, and it
  needs the paid developer account). WeatherKit stays the fallback if Open-Meteo's terms or
  uptime fail us.
- D4. The model (MT-16, MT-89) → a Bayesian logistic regression (a Laplace approximation, fitted on
  the device by Newton's method, deterministic) on the person's own hours, with weak priors from
  the studies the onboarding cites: falls in pressure, temperature drops and humidity rises lean
  towards more risk, everything else starts at zero. The features include what follows each hour
  (the pressure's changes and low over the next day, the temperature's and humidity's changes),
  from the history in training and from the forecast for now. There is no risk before the first
  migraine (MT-66); from then the model fits and gives a risk with an interval, and its certainty
  ("too early to tell" to "strong pattern") comes from how wide that interval is. A model learns
  only from hours since the person began logging (the start of their earliest entry of any kind):
  an hour before then without an entry says nothing, so it is never a negative example, and an
  ordinary day compared with an episode must lie wholly after it. The owner asked for predictions
  from the first migraine on 2026-12-20 (MT-89), replacing "no risk until 5 migraines". Rejected:
  SGD logistic regression needing 5 migraines (months of waiting), Core ML or Create ML on-device
  training (updatable models are limited, hard to reproduce in a test and hard to sync, see D8),
  and a fixed threshold alone (it never learns the person).
- D5. How a prediction reaches the person (MT-17) → a risk level on the home screen always, and
  a local notification when the risk for the next 24 hours turns high, at most once a day.
  A widget follows the Watch complication (MT-28). Rejected: push notifications (they need a
  server, N1).
- D6. Recording while the app isn't open (MT-18) → the barometer records while the app is open.
  Background app refresh fills the gaps from the weather source's hourly history (D3) at the last
  known coarse location. Location stays when-in-use only. Rejected: background location updates
  (Always permission, battery, App Review), and sampling the barometer from background refresh
  (iOS schedules it too rarely to rely on).
- D7. Whose data (MT-19) → each person uses their own iPhone with their own private history,
  synced only to their own devices (D8). One person seeing another's data, through CloudKit
  sharing, is opt-in and left for later.
- D8. Sync (MT-20, the owner's decision) → the history, the migraine log and the model sync
  through the CloudKit private database, tied to each person's Apple Account and counted against
  their iCloud storage. The developer can't read it. Rejected: one device only, the public
  database, and a server of our own (N1). The shared database is kept for D7's opt-in sharing.
  Without iCloud the data stays on the device.
- D9. A migraine entry (MT-21) → its start (one tap), an optional end ("it's over", one tap) and
  an optional severity (mild, moderate, severe, three big buttons, matching HealthKit's headache
  severity, MT-30). Rejected for now: notes, medication taken and other triggers (more to enter,
  less used by the model, and N5).
- D10. How long the history is kept (MT-22) → one reading a minute at most is stored, kept as
  is for 90 days; older readings are downsampled to hourly means (with the hour's lowest and
  highest) and kept forever. The model works from hourly values. Rejected: every reading forever
  (about 86,000 a day of recording, too much to sync), and dropping old readings (the long history
  is the point).
- D11. The map (MT-23) → the pressure change around the person: a grid of points around their
  coarse location from the weather source (D3), colored by the 3-hour change, so an incoming front
  shows. Rejected: national isobar charts (static images, US-only, hard to read at a glance).
- D12. Devices (MT-25, the owner's decision) → iPhone first; Apple Watch (MT-28); the iPad only
  if it stays in sync with the phone, the trained model included (MT-29).
- D13. Distribution (MT-24, the owner's decision) → the owner's paid Apple Developer Program
  team; TestFlight first for the people it's built for, then the App Store as Headfront (MT-32).
  Bundle ID `io.github.tyler-keith-thompson.migrainetracker`, on the owner's GitHub account so it
  needs no domain, and unchanged by a display-name change. GPL-3.0 stays, with an App Store
  exception (an additional permission under section 7, in `APP_STORE_EXCEPTION.md`); dependencies
  stay permissively licensed, and a contribution is accepted only under the exception too.
  Rejected: installs from Xcode only (no iCloud, HealthKit or TestFlight), relicensing to a
  permissive license (the owner chose GPL), and a bundle ID on a domain the owner would have to
  keep.
