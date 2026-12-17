# MigraineTracker

MigraineTracker is an iPhone app for people whose migraines follow changes in barometric
pressure. It records the pressure where they are and keeps a long history of it, from the
iPhone's own barometer and from national weather sources (the US for now). With one tap they can
log when a migraine starts. An on-device model learns from that history and warns them when a
migraine looks likely. The app is built to be easy to read, with big buttons and dark mode, and it
shows the history as a histogram and the pressure around them on a map.

## Running

MigraineTracker is an iOS app in SwiftUI and requires Xcode with Swift 6.4 and an iOS 18 simulator.

```sh
just run          # the app, in the simulator .bazelrc names
just test         # lint, then every test, the view and snapshot tests in the simulator
just smoke        # the XCUITest smoke test against the built app
just generate     # an Xcode project in xcode/, for the debugger and previews
just phone-provision   # once per new iPhone: Xcode registers it and makes the signing profile
just phone-install     # a debug build on the connected iPhone, waiting for it to be unlocked
```

The first time it opens, the app explains why it would like your location and asks only if you
say yes. After that it opens on the sea-level air pressure for your area, in very large type, with
the time it was read, and under it the pressure right where your iPhone is, by its barometer.
Until the weather data arrives, the barometer's reading is the large figure. It shows inches of
mercury unless you pick hectopascals in Settings, and the app
remembers your pick. While it's open it reads the iPhone's barometer and keeps every reading in the
history, with the rough area you were in if you allowed it. A large "I have a migraine" button at
the bottom of the screen logs a migraine that starts now, and the screen says what time it was
logged, with an Undo button for ten seconds in case you tapped by mistake. History charts how often
the pressure stood at each level over the past day, week or month, or all of the history, in two
separate histograms: the weather's sea-level pressure and your iPhone barometer's. Under them it
lists every migraine you've logged, newest first, each with a Delete button.

The history also keeps the weather's hourly sea-level pressure for your area, from
[Open-Meteo](https://open-meteo.com). The first time the app has your location it fetches the last
90 days. After that it fills in missing hours when it opens, every 15 minutes while it's open, and
in background refresh. The only things sent to Open-Meteo are your location rounded to about a
kilometer (two decimal places) and the dates wanted, over TLS 1.3. Nothing else about you is sent.

## Modules

| Module | Holds |
|---|---|
| `BarometerService` | The air pressure where the person is, read from the iPhone's barometer as `PressureReadings` |
| `PressureUnits` | The unit pressure is shown in, inches of mercury unless the person picks hectopascals, and how every screen writes a pressure or a change in it |
| `PressureTrend` | Whether the air pressure is rising, steady or falling, from its change over the last three and twenty-four hours, as `PressureTendency` |
| `PressureHistogramModule` | How often the pressure stood in each range, from one source's readings: hourly for the weather, by the minute for the barometer, as `PressureHistogram` |
| `PressureTimelineModule` | One source's pressure over time for a line chart, as `PressureTimeline`: the mean in each stretch of time, at most 500 points, with a gap wherever the history has one |
| `EnvelopeEncryption` | The data key health records are sealed with (AES-256-GCM), kept in the Keychain wrapped to this device's X-Wing key |
| `PressureHistory` | Every pressure reading the app has taken, sealed and kept on the device, and read back by time range: at most one a minute, and the barometer's summed up by the hour once 90 days old |
| `MigraineLog` | Every migraine the person has logged, sealed and kept on the device, read back by time range, and removed when logged by mistake |
| `TrainingSetModule` | The examples the migraine model learns from, as `TrainingSet`: one for each hour with a weather reading, holding the weather's and the barometer's pressure and how it changed over the last 1, 3, 6, 12 and 24 hours, and whether a migraine started in the day after |
| `LocationService` | Roughly where the person is, from the iPhone's location services once they allow it |
| `WeatherHistory` | The weather's hourly sea-level pressure at a rough location, from Open-Meteo's forecast and historical archive, and which hours to ask it for (`WeatherGaps`, `BackfillPlan`) |
| `HistoryBackfill` | Fills the history's missing hours from the weather source: 90 days back the first time, then when the app opens, every 15 minutes while it's open, and in background refresh, compacting the history after |
| `SampleData` | A synthetic week of pressure and migraines for trying the screens by hand, as `SampleWeek`: the weather's pressure every hour, dropping 10 hPa over the last 12, the barometer's every minute for the last three hours, and three migraines, one as the drop starts |
| `SampleDataDrawer` | The debug drawer's Sample Data entries, `SampleDataPlugin`, in debug builds only: seed the history and the migraine log with a `SampleWeek` ending now, or clear both, each after asking and each running to the end with the drawer closed (iOS) |
| `DesignSystem` | Colors and fonts for light and dark mode and Dynamic Type (iOS) |
| `HomeFeature` | The home screen, `HomeView`: the weather's sea-level pressure now in the person's unit, with the barometer's under it (or alone, until the weather's arrives), the first barometer reading of each minute recorded into the history with roughly where it was read, whether the pressure is rising, steady or falling by the weather source's readings, and the button that logs a migraine, with Undo for ten seconds after (iOS) |
| `HistoryFeature` | The history screen, `HistoryView`: histograms and line charts of the weather's sea-level pressure and the barometer's over the past day, week or month, or all of it, each line marking the migraines in it behind a button that hides or shows them, and every migraine logged, newest first, each with a button that deletes it (iOS) |
| `SettingsFeature` | The settings screen, `SettingsView`: the unit every pressure shows in (iOS) |
| `LocationPermissionFeature` | The screen that explains why the app asks for the location, `LocationPermissionView` (iOS) |
| `RootFeature` | The app's first view, `RootView`: the location permission screen until the person has been asked, then Home, History and Settings under a bar of three large buttons (iOS) |

## Development

Bazel is the only build. Its `BUILD.bazel` files are generated from `scripts/modules.py`.

| Command | Does |
|---|---|
| `just test` | Build and run every test |
| `just modules` | Regenerate every `BUILD.bazel` from `scripts/modules.py` |
| `just docs` | The DocC site into `.build/docs` |
| `just run` | The app in the simulator |
| `just lint` | SwiftLint and a11y-check over every first-party target |
| `just smoke` | The XCUITest smoke test against the built app |
| `just phone-provision`, `just phone-install`, `just phone-install-release` | The connected iPhone, registered for signing; a debug or optimized build, installed on it once it is unlocked |
| `just record-snapshots` | Every snapshot reference, re-recorded into the workspace |
| `just generate` | An Xcode project from the Bazel graph, in `xcode/` |

`AGENTS.md` describes the layout, the workflow and the house rules; `docs/agents/` holds its
step-by-step how-tos.

## License

GPL-3.0, with an exception that lets the app ship through the App Store and TestFlight. See
`LICENSE` and `APP_STORE_EXCEPTION.md`.
