# MigraineTracker: triage charter

## What it is
An iPhone app (SwiftUI, from the owner's project template) for people whose migraines follow
changes in barometric pressure, starting with the owner's father and wife. It records the pressure
where the person is, keeps a long history, lets them log a migraine with one tap, and trains an
on-device model on their own history to warn them before one is likely. Above all it is easy to read
and use: big buttons, large text, dark mode.

## In scope
- Recording barometric pressure at the person's location, from the iPhone's barometer and location
  and from national weather sources (US first), and keeping a long local history of it.
- Logging migraines (start, end, how bad) with large, one-tap controls.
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
- N6. Ads, analytics that leave the device, or anything that sells or shares the data.
- N7. Small, dense, or gesture-only controls. Every action has a big, labelled button.

## Rules a request must fit
- Licensed GPL-3.0: no dependency whose license is incompatible with GPL-3.0 (App Store
  distribution questions go to the owner, see Open questions).
- Weather sources must be free to use for this purpose without the user paying; a source that
  needs a key we can't ship is a question for the owner.
- Every screen works at the largest accessibility text size and in dark mode, with snapshot tests
  for both (AGENTS.md, App).
- Services hold no UI and sit behind `@Mockable` protocols; time, location, sensors and network are
  seams tests replace (AGENTS.md, Seams and composition).
- Location and sensor use asks permission with a plain explanation, and the app still works
  (manual or weather-only data) when it is refused.
- The prediction is reproducible in tests: a fixed history and seed gives a fixed answer.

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

## Decisions
- D1. Where data comes from → the iPhone barometer (CMAltimeter) is the primary local reading;
  national weather sources fill in when the phone isn't recording, give sea-level pressure, and
  supply the map. US first.
- D2. Where the model runs → on the device, trained from the person's own data. Nothing leaves the
  phone for training.

## Open questions
- Which US weather source(s) to use for current and historical pressure and the map: NOAA/NWS
  (api.weather.gov, free, no key), Apple WeatherKit (needs a paid developer account and has a
  call quota), Open-Meteo (free, covers other countries), or a mix.
- What kind of on-device model to start with: a simple threshold on pressure change rate, a
  logistic regression updated on the device, or Core ML / Create ML on-device training; and how many
  logged migraines it needs before it starts predicting.
- How a prediction reaches the person: a local notification, a widget, an in-app risk level, or
  all of these, and how far ahead it should warn.
- How the app records pressure while it isn't open (background location updates, background app
  refresh, or weather history filling the gaps), given iOS limits on background sensor access.
- Whether the father and the wife each use their own iPhone with their own private history, or
  whether one person (the owner) can see or help with another's data, for example through iCloud
  sharing.
- Whether the history should sync or back up through iCloud (CloudKit) or stay on one device only.
- What a migraine entry holds beyond its start time: end time, severity, notes, medication taken,
  other triggers.
- How long "a long history" is: keep every reading forever, or downsample older readings.
- What the pressure map shows: a national isobar or pressure-change map from a weather source, or
  readings around the person's own location only.
- How the app is distributed (TestFlight, the App Store, or installs from Xcode) and the bundle ID
  and developer team to use, since the App Store's terms and GPL-3.0 are a known conflict.
- Whether to support Apple Watch or the iPad as well as the iPhone.
