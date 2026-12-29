# MigraineTracker

MigraineTracker is an iPhone app for people whose migraines follow changes in barometric
pressure. It records the pressure where they are and keeps a long history of it, from the
iPhone's own barometer and from national weather sources (the US for now). It runs on the iPad too,
and the screens lay out for its wider display. An iPad with a barometer fills the minutes the
iPhone missed, unless it was somewhere else. With one tap they can
log when a migraine starts. Once they have logged five migraines, an on-device model learns from
that history and warns them when a migraine looks likely. The app is built to be easy to read, with text at the standard sizes that grows with Dynamic Type, one main button a screen and dark mode, and it
shows the history as a histogram and the pressure around them on a map.

## Running

MigraineTracker is an iOS app in SwiftUI. It needs Xcode with Swift 6.4 and runs on iOS 26 or
later.

```sh
just run          # the app, in the simulator .bazelrc names
just test         # lint, then every test, the view and snapshot tests in the simulator
just smoke        # the XCUITest smoke tests against the built app
just run-watch    # the Apple Watch app, in the watch simulator
just watch-smoke  # checks the watch app launches
just generate     # an Xcode project in xcode/, for the debugger and previews
```

To put it on a family member's iPhone, turn on Developer Mode on that iPhone and connect it to the
Mac once so the Mac is trusted. Then:

```sh
just phone-provision   # once per iPhone: Xcode registers it and makes the signing profile
just phone-install     # a debug build, installed and opened once the iPhone is unlocked
just phone-install-release   # the same, optimized and without the debug drawer
```

To send a build to testers through TestFlight, store the App Store Connect API key and the contact
Beta App Review calls in the Keychain once, then ship each build with one command:

```sh
just asc-key        # once: the API key's ID, issuer ID and .p8 file
just beta-contact   # once: the name, email and phone Beta App Review calls
just testflight     # build, sign, upload, give it to the group Testers, submit it for review
```

The App Store listing is kept in `fastlane/`: the text, the age rating, the App Privacy answers and
the screenshots, which are drawn from sample data. Uploading it never submits the app for review.

```sh
just app-store-screenshots   # draw the iPhone and iPad screenshots
just app-store-check         # check the listing against App Store Connect's limits, uploading nothing
just app-store-metadata      # upload the text, age rating and screenshots
just app-store-privacy       # upload the App Privacy answers (signs in with an Apple ID)
```

The app uses HealthKit, so it signs only with its own profile, which has the HealthKit capability,
never the team's wildcard one. A profile made before the app used HealthKit lacks it: run
`just phone-provision` again to get a new one.

## Screens

- Location: the first time it opens, the app explains why it would like the iPhone's rough
  location and asks only if the person says yes. It works without it, with the iPhone's barometer
  alone.
- Home: the sea-level air pressure for the person's area in large type, with when it was read,
  the curve of its last day, and one line on how far it moved in three hours and what the forecast
  says of the day ahead. Then the risk, with one line on why, and "Details", which holds the
  pressure right where the iPhone is, from its barometer (until the weather data arrives, that is
  the large figure), the change over a day, the full reason and the other kinds' risks. A big "I have a
  migraine" button logs a migraine that starts now, with Undo for ten seconds. Once Undo is gone,
  the migraine also goes to the Health app as a headache; the first time, the app asks first with
  Health's own screen. Under it, "Log another kind of pain" logs a headache, joint pain (saying
  where, if the person wants), back pain, or another kind they name, the same way. Only migraines
  and headaches go to Health. When the person's main kind isn't migraine, the big button names it
  ("I have joint pain"). The risk model still learns from migraines alone. Once something is
  logged, the screen asks "Anything that came before it?" over large buttons: poor sleep, stress,
  alcohol, caffeine, skipped meal, period, bright light or screens, strong smell, or Other, with a
  short name. Each tap is saved at once. Nothing has to be picked, and the big button still logs
  with one tap.
- History: Day, Week, Month and All buttons over two line charts of the pressure over time, one
  for the weather's sea-level pressure and one for the iPhone's barometer, each with every migraine
  marked. Under them are two more line charts of the weather's temperature and humidity, marked
  the same way. A button hides or shows the marks. Under the lines, a histogram for each source of
  how long the pressure stood at each level, then everything logged, newest first, each entry
  named by its kind, with what came before it ("Before it: poor sleep, stress"), a button that
  opens the same buttons as Home's to add or change that, and a Delete button.
- Settings: inches of mercury, the default, or hectopascals; Fahrenheit or Celsius, which
  starts as the one used where the person lives; and the person's main kind of pain, which the big
  buttons on the iPhone and the watch log (migraine to start with).
- Apple Watch: one screen. At the top is the weather's sea-level pressure from the iPhone, in
  large type and the unit picked in Settings, beside an arrow for its trend and over the trend in
  words ("Pressure falling fast") and its change in three hours, then the risk from the iPhone as a
  small badge. Until the iPhone has sent a figure, the barometer's reading takes the top line, and
  before either there is "--". Under them is a big "I have a migraine" button (or the main kind
  picked on the iPhone), with Undo for ten seconds after, and under it a smaller "Log another kind of
  pain", which asks which kind, where a joint pain is, or a name. A turn of the Digital Crown shows the time
  the figure is for (or how old it is, once over three hours), the watch's own barometer reading and
  a button, "What the symbols mean", that explains each symbol. Once Undo is gone the migraine goes
  to the iPhone's log, and from there to Health. It stays on the watch until the iPhone says it has
  saved it, and is sent again if a transfer fails or when the watch app next opens. A migraine
  deleted on the iPhone doesn't come back from the watch.
- Siri on the Apple Watch, without opening the app: "Log a headache in Headfront" (or "Log pain in
  Headfront", for the main kind), "What's my migraine risk in Headfront" and "What's the pressure in
  Headfront". Before it logs pain already logged on the watch in the last two hours, it asks. The risk
  and the pressure are the ones the iPhone sent last, and Siri says how old they are once they are
  over three hours old.

## Where the pressure comes from

Two sources, kept apart:

- The weather: hourly sea-level pressure for the person's area from
  [Open-Meteo](https://open-meteo.com), which serves the national weather models (NOAA's in the US).
  The first time the app knows the location it fetches the last 90 days, then fills in missing
  hours when it opens, every 15 minutes while it's open, and in background refresh. This is what
  follows weather fronts. With each hour come the air quality and, in Europe, the pollen, from
  Open-Meteo's air quality API (the CAMS European air quality forecasts, ENSEMBLE data): PM2.5,
  PM10, ozone, nitrogen dioxide and the US Air Quality Index. Both are CC BY 4.0, credited in
  Settings.
- The barometer: the pressure right where the person is, which also moves with height (stairs,
  hills, a lift). The iPhone's records only while the app is open, at most one reading a minute.
  The Apple Watch's does the same while its app is open, and its readings join the iPhone's in the
  history.

Barometer readings older than 90 days are kept as one summary an hour (average, lowest, highest).

## Privacy

The pressure history and the migraine log stay on the iPhone, and on the Apple Watch a migraine
logged there stays only until the iPhone has saved it. There are no accounts and no ads, and usage
notes, crash reports and error logs go out only if the person turns that on. The
[privacy policy](https://tyler-keith-thompson.github.io/MigraineTracker/privacy/) has the details.

- Every reading and every migraine, with what came before it, is encrypted before it is stored
  (AES-256-GCM). The key lives in the iPhone's Keychain, wrapped with a post-quantum hybrid key
  (X-Wing), and the files also have the iPhone's own data protection.
- The only thing that leaves the iPhone is the request for weather and air quality data: the
  location rounded to about a kilometer (two decimal places) and the dates wanted, sent to
  Open-Meteo over TLS 1.3. Nothing else about the person goes with it.
- Location is used only while the app is in use, and only if the person allows it.
- The calendar is read only if the person allows it in Settings, on the iPhone, and only for how
  busy each day is: the hours booked and how many events there are. Titles, people, places, notes
  and calendar names are never read, and nothing from the calendar is stored or sent anywhere.
  Saying no changes nothing else.
- With the person's permission, each migraine is saved to the Health app on the iPhone as a
  headache: when it started (and ended, once the app records that) and how bad it was, if known.
  Deleting it in the app deletes it from Health. The app also reads the headaches other apps have
  saved in Health, and they stay on the iPhone. Saying no, or a device without Health, changes
  nothing else in the app.
- A migraine logged on the watch is encrypted on the watch the same way, and goes to the iPhone
  over the paired devices' own encrypted connection: its identifier, when it started, and its end
  and severity once the app records them. The iPhone answers with the identifier alone, and keeps
  the identifiers it has received (random numbers that say nothing about the migraine), protected
  like the log, so a migraine deleted on the iPhone isn't saved again.
- While its app is closed, the watch goes on recording how much the wearer moves, for up to 12 hours
  after each time it's opened, if they allow motion access. Only a summary of each hour goes to the
  iPhone, over the same connection: how much was recorded, the average movement, the minutes still
  and whether the watch was worn. The iPhone keeps the summaries encrypted for 400 days, each with
  when it arrived, and they never go to iCloud.
- The watch's barometer readings (a pressure and a time each, no location) go to the iPhone over
  the same connection, and are never stored on the watch. The iPhone sends the watch only the
  newest sea-level figure, its time, its three-hour change and the unit.
- The app's logs never contain a pressure, a location or a migraine.

## Modules

| Module | Holds |
|---|---|
| `BarometerService` | The air pressure where the person is, read from the device's barometer as `PressureReadings`, and the motion access it needs, asked for by starting it; `PressureReading`, which carries the `DeviceFamily` that took a barometer reading (iPhone or iPad) and the rest of the hour's weather (`WeatherConditions`) and its air quality (`AirQuality`) when it comes from the weather source, with when it was fetched, so an estimate of the hour in progress gives way to the hour's settled reading; `PressureSource`, the barometer, the weather source or its forecast; `LocationFixes` and the 2 km same-place rule, since a barometer reads the air at its height |
| `Onboarding` | Which pages of the onboarding the person has seen, kept between launches, as `OnboardingRecord`, each page an `OnboardingPage` |
| `OptionalFeatures` | The features a person can try before they are for everyone, each off until they turn it on in Settings, the picks kept on the device and never sent, as `OptionalFeaturePreference`, each feature an `OptionalFeature` |
| `PressureUnits` | The unit pressure is shown in, inches of mercury unless the person picks hectopascals, told to whatever listens each time they pick one, and how every screen writes a pressure or a change in it; and the unit temperature is shown in, `TemperatureUnit`, Fahrenheit or Celsius as the region measures until the person picks one |
| `PressureTrend` | Whether the air pressure is rising, steady or falling, from its change over the last three and twenty-four hours, as `PressureTendency`, and `PressureOutlook`, the forecast's largest change over the next day and when, or that it stays steady |
| `PressureHistogramModule` | How often the pressure stood in each range, from one source's readings: hourly for the weather, by the minute for the barometer, as `PressureHistogram`, and joined into at most a few wider ranges for a chart's bars |
| `CalloutPlacementModule` | Where the callout of a moment picked on a chart stands over its plot, as `CalloutPlacement`: flush with the edge of the half the moment isn't in, one width wherever the moment is in that half |
| `PressureTimelineModule` | One source's pressure over time for a line chart, as `PressureTimeline`: the mean in each stretch of time, at most 500 points, with a gap wherever the history has one and, for the barometer, where the device or the place changes, and the forecast's line where the weather's stops; `ConditionTimeline`, the weather's temperature or humidity, or the US Air Quality Index, over time in the same way, and its forecast's line where the weather's stops; `PressureMoments`, the stretches a person can select on the lines, each with every source's pressure, its change over 3 hours, the temperature, humidity and air quality index, the migraines in it, and whether it is in the forecast; `TimelineScrub`, the selection and the haptic each move calls for; `BarometerDepartures`, the hours the barometer moved differently from the weather; and `BackdatedStart`, when a migraine added at a moment started, held between the period's start and now, with any migraine logged within an hour of it |
| `EnvelopeEncryption` | The data keys health records are sealed with (AES-256-GCM), kept in the Keychain wrapped to this device's X-Wing key, each record opened with the key it names |
| `KeySharing` | The data keys shared between the person's devices through their private iCloud database, only as envelopes sealed to each device's own X-Wing key |
| `PressureHistory` | Every pressure reading the app has taken, never a forecast, sealed and kept on the device, and read back by time range, the weather source's with the rest of the hour's weather and its air quality: at most one a minute (an hour's settled reading over the estimate fetched while it was in progress, an iPhone's barometer reading over an iPad's), and the barometer's summed up by the hour once 90 days old; an iPad's readings join the series unless the iPhone was more than 2 km away within the hour |
| `MigraineLog` | Every migraine, or other kind of pain (`PainKind`: headache, joint pain and where, back pain, or one the person names), the person has logged, sealed and kept on the device, read back by time range, its `Triggers` (what came before it: poor sleep, stress, alcohol, caffeine, skipped meal, period, bright light or screens, strong smell, or one the person names) changed in place, and removed when logged by mistake; `MainPainKindPreference`, the kind the big buttons log; `PainKind.Category`, the kind each risk model is for (joint pain anywhere is one); and `PainKindFilter`, which kinds a screen shows |
| `Hunches` | The rules the person writes about what comes before their pain (`Hunch`): one to three conditions, all holding at once, each on the weather's or the barometer's pressure, the temperature, the humidity or the US Air Quality Index, its level or its change over 3, 6, 12 or 24 hours against a threshold, about one kind of pain or every kind; sealed and kept on the device in `HunchStore`, changed and removed when the person says, and synced |
| `CloudSync` | The pressure history, the pain log and the person's hunches kept the same on each of the person's devices through their private iCloud database, every record sealed as its store keeps it with its hour sealed beside it, each entry and hunch the version changed last and a deleted one staying deleted, and `SyncStatus`, where syncing stands, which Settings shows |
| `HealthService` | Every migraine and headache logged (no other kind), saved to the Health app as a headache with its time and severity and deleted from it with the migraine, and the headaches other apps saved there read back; the Health data predictions may learn from, and the taken doses of the medications the person picks; all of it optional |
| `HealthTimelineModule` | The person's nights of sleep and days of heart rate variability over a span of time, as `HealthTimeline`: a mark a day, or a week's mean past about three months, and nothing where nothing was recorded |
| `MigraineLogging` | Logging a migraine with Undo for ten seconds after, the same on Home and History: `MigraineLogState`, where it stands and the work each state waits on; `UnkeptMigraines`, the migraines any screen is still saving or offering Undo for; `LostMigraines`, the entries whose save, removal or edit failed after the person left the screen, which the app offers to try again; `HealthSync`, which copies each migraine or headache to Health once Undo can't take it back and deletes it from there, in order on the shared queue, trying again later a deletion that failed or that the app's end cut short (`PendingHealthRemovals`); and `TriggerSelection`, where an entry's triggers stand on a screen while each tap is saved; the look through the log for an entry a new one probably repeats is here too |
| `WatchTransfer` | What travels between the Apple Watch and the iPhone. Migraines: on the watch, `MigraineSender` keeps each in the watch's own sealed log, offers Undo for ten seconds, sends it once Undo is gone, sends a failed transfer again, and removes it once the iPhone's receipt arrives; on the iPhone, `MigraineReceiver` keeps each once however often it arrives, even after it was deleted, and sends the receipt. Pressure: on the watch, `BarometerRecorder` sends the barometer's first reading of each minute, ten to a transfer, `PressureReportReceiver` keeps the newest `PressureReport` the iPhone sent, and `PressureReportKeeper` keeps it in the `PressureReportStore` the complications read and asks them to draw it, `PressureReportRequester` asks the iPhone for the newest one each time the app opens, and `WatchBackgroundDelivery` holds the app's time in the background until a delivered report is kept; on the iPhone, `WatchInbox` hands each delivery to the receiver it's for, `PressureReadingReceiver` keeps each watch reading in the history once, and `PressureReportSender` sends the weather's newest sea-level pressure, its trend, the migraine risk and the person's main kind of pain after each fill, each time the person picks a unit or a main kind and each time the risk is worked out, with priority for the watch face when it changes what the face shows, and `PressureReportResponder` answers the watch when it asks, after a fill when the weather is old. Movement: on the watch, `MovementRecorder` records it while the app is closed and sends a summary of each hour once the app is opened again; on the iPhone, `MovementHourReceiver` keeps each with when it arrived. Each migraine carries its kind; one from an older watch app reads as a migraine. A question about the risk answered on the watch: `RiskQuestionAnswerSender` keeps a Yes in the watch's log as the question's own entry, which `MigraineSender` sends, and sends a No, which `WatchInbox` hands to the iPhone's answer handler, as a No tapped there is |
| `Announcements` | What a screen has VoiceOver say when words appear after a tap, on the iPhone and the Apple Watch, as `AnnouncementService` |
| `WatchHomeFeature` | The Apple Watch's one screen, `WatchHomeView`: the sea-level pressure the iPhone sent with its trend's arrow, words and change, the risk as a small badge, and the button that logs the main kind of pain the iPhone sent, says so once it has and asks before it logs a probable repeat of what it or Siri logged on the watch, with Undo; a smaller button that logs another kind, picked in a sheet of large buttons; the watch barometer's reading and "What the symbols mean", a legend, a turn of the Digital Crown below; and `WatchRiskQuestionResponder`, the watch app's notification delegate, which registers the risk question's Yes and No and sends the one tapped on the wrist on to the iPhone, or says so in a notification when a Yes couldn't be saved |
| `PressureWidgetFeature` | The Apple Watch's complications and Smart Stack widget, `PressureWidget`: the trend of the sea-level pressure the iPhone sent, always as an arrow, and the migraine risk for the next 24 hours, each named in words; the round faces show one alone, the risk when there is one; saying how old the report is once it is over three hours old. And, on watchOS 27, `LogPainWidget`: one large button that logs the main kind of pain from the Smart Stack without opening the app, then says when it was logged, or that it wasn't saved |
| `CalendarService` | How busy each day of the person's calendar is, read on the iPhone once they allow it: for each day, the hours its timed events book (overlaps counted once) and how many timed and all-day events it holds, from the events' times alone, never their titles, people, places, notes or calendars; nothing is stored |
| `WatchMovement` | How much the Apple Watch moves, an hour at a time: `MovementHour` holds the seconds recorded, the mean movement, the minutes still and whether the watch looks worn, worked out from the accelerometer the watch records while its app is closed; and `MovementHourStore` keeps the hours on the iPhone, encrypted, for 400 days, each with when it arrived (`ReceivedMovementHour`), so the model learns only from hours the iPhone already had |
| `TrainingSetModule` | The examples the migraine model learns from, as `TrainingSet`: one for each hour with a weather reading, holding the weather's and the barometer's pressure and how it changed over the last 1, 3, 6, 12 and 24 hours (the barometer's only on one device at one place), how the weather's temperature, dew point, feels-like temperature, humidity, cloud cover, wind and gusts changed over the last 3, 6, 12 and 24 hours, the rain over the last hour and the last 3, 6, 12 and 24, each air quality value (PM2.5, PM10, ozone, nitrogen dioxide, the US Air Quality Index and each pollen) and how it changed over the last 24 hours, the context beyond the weather (the hour and day of the week, weekends, US federal holidays, the day's length and sunrise and sunset where the person was, how far their time zone and the ground's height moved in the last day or three, and how busy their calendar is that day and the next), the Health data the person shares and their usual values over the 30 days before (`HealthBaselines`), and the medication doses they logged as taken (as-needed ones only up to the label's horizon, a day, before the hour), how much their Apple Watch moved over the 24 hours before and how much of them it was still, against the same clock hours the day before, counting only the hours that had reached the iPhone by then, what followed the hour (the pressure's change over the next 6, 12 and 24 hours and its low over the next day, and the temperature's and humidity's changes), read from the forecast for the hour of now, what the person had logged by the hour (`PainLog`: the attacks of the model's own kind, the entries of each other kind of pain over the last day and week and how lately, and the triggers noted over the last 3 days, an entry added or changed later counting only from then on), whether a migraine started in the day after, and how much the hour counts (more before a No to the app's question, less in a long stretch with nothing logged or answered); and the forecast's own hours after the history's, each read like an example's weather (`TrainingSet.ForecastHour`) |
| `MigrainePrediction` | The risk model: `BayesianLogisticRegression`, fitted to a `TrainingSet` on the iPhone with weak priors from published studies, one for each kind of pain. From the first one logged it weighs the pressure and what follows it, the rest of the weather, the air quality, the context, the Health data, the medication doses, the watch's movement and what else was logged, headaches before migraines among it; each of these but the pressure is held back while few are logged, so a chance pattern doesn't move the risk. It gives no risk until the first is logged (`InsufficientData` says what it waits for), and learns only from the hours since the person began logging. `MigraineRisk` holds the risk for the next 24 hours, its interval, its `RiskLevel` (low, moderate or high) against the person's usual chance, and its `RiskCertainty`. It also has `RiskAssessments`, each kind's; `MigraineMatch`, whether the weather around now looks like the weather around the person's episodes, more than their ordinary days do; `HighRiskAlert`, when to ask about a high risk (once a day, at an early sign or better, not in the 12 hours after an entry) and the night's peak to ask about once the quiet hours end; `QuietHours`; and `DayAheadPrecision`, whether the day-ahead predictions are right 9 times in 10, which earns a warning ahead |
| `InsightsModule` | What tended to come before one kind's episodes more often than on the person's ordinary days, as `Insights`: each episode compared with the same hour and weekday in pairs of weeks, one to four weeks before and as many after, over 27 named events in the weather, the air, travel, the calendar and the Health data the person shares (short sleep, heart rate variability, resting heart rate and wrist temperature off their own usual, drinks, extra caffeine, fewer steps, a day of their period, compared with weeks one to three alone), kept only when they pass a correction for checking many at once, each with its counts and how sure it is in words, and, below 5 episodes with data around them, how many wait for the week after them, how many can never be compared, and when patterns can start; from the first episode, one early look at the rare events before the latest ones, each with how many of them it came before and how many of the person's ordinary days it comes on (`EarlyLook`), too early to tell; and, for each of the latest ones, the weather around it (`WeatherAround`): the pressure then, how the pressure, temperature and humidity changed over the 3, 6, 12 and 24 hours before, what came in the 8 hours after and how low the pressure went in the day after, each beside how often ordinary days at the same hour did the same, with a summary of what they shared and the nearest ordinary day that matched in part; and `HunchCheck`, how a hunch the person wrote holds up: before how many of their episodes it held (from a day before to 8 hours after each), on how many of their ordinary days, how sure that is, when it last held and the first hour the forecast says it holds again |
| `SummaryWriting` | The words of the Insights summary: `SummaryDraft`, the facts and the sentences a template writes from them, and `SummaryWriter`, which rewrites them with Apple's on-device language model where it is available and keeps the template's words when it isn't, when it fails, or when its words change, drop or add a number, a date, a unit or a claim; nothing leaves the device |
| `LocalNotificationsModule` | The device's own notifications, on the iPhone and the watch: whether the person allows them (`NotificationPermission`), asking, and showing one at once, never pushed |
| `RiskQuestionModule` | The question a notification asks when a kind's risk turns high (`RiskQuestion`: here now, or around an hour of the night just past), carried in the notification; its Yes and No (`RiskQuestionCategory`), answered from the lock screen, the same on the iPhone and the watch; the person's answer (`RiskQuestionAnswer`), the entry a Yes logs, named by the question, so one answered twice or on both devices is kept once, and when it starts; the notification that says a Yes wasn't saved; and `RiskQuestionAnswerHandler`, the seam that acts on an answer |
| `RiskWords` | The words for the risk of a kind of pain, the same on Home and in Siri's answer: `MigraineRiskLabel`, its level, one line on why, what the forecast shares with the person's own days and how sure it is, or what the app still waits for |
| `MigraineRiskService` | Works out the risk of each kind of pain logged, now and after each weather fill, from a model of that kind's own, fitted again when the hour moves, one of that kind is logged or removed, or an update changes what it learns from; keeps them sealed on the iPhone, and, when a kind's risk turns high, asks whether it is here ("Are you having a migraine?") with Yes and No answered from the lock screen, once a day at most for each kind, never in the person's quiet hours, asking about the night's highest risk once they end, and warns ahead instead only once that kind's day-ahead predictions are right 9 times in 10; Yes logs the kind, or a notification says it couldn't be saved, and No is kept sealed; before a kind's model can be fitted it gives no risk for it and sends nothing. Each risk reads the watch's hours of movement, and the next days' forecast where the person is, takes in what is in the log now, a headache logged a minute ago too, and says whether the forecast looks like the weather around that kind's episodes; a person who turns that on is told when it does, once a day at most for each kind, and, likewise, when one of their hunches holds now or in the next 12 hours |
| `SiriIntents` | What Siri, Shortcuts, Spotlight and the Action button do with the app, without opening it: log a migraine or other pain now or from an earlier start, asking first when it may be logged already, though never on a locked iPhone, where it gives nothing of the log away; say the risk of the person's main kind of pain, once the iPhone is unlocked; and say the pressure, its trend and the forecast's day ahead. `HeadfrontShortcuts` holds the phrases |
| `WatchSiriIntents` | What Siri and Shortcuts do with the Apple Watch app, without opening it: log a migraine or other pain starting now, asking first when it may be logged already, and send it to the iPhone; say the risk of the person's main kind of pain, once the watch is unlocked; and say the pressure and its trend. The risk and the pressure are the ones the iPhone sent last, with their age once they are over three hours old. `HeadfrontShortcuts` holds the phrases. `LogMainPainIntent` is what the Smart Stack's log button runs |
| `IntentSupport` | What the iPhone's and the watch's intents share: `IntentGate`, which each waits at until its app has registered the stores it keeps on disk, and the words Siri says for a time, for the pressure and its trend, and for how old the weather is |
| `LocationService` | Roughly where the person is, from the iPhone's location services once they allow it |
| `WeatherHistory` | The hourly weather at a rough location, from Open-Meteo's forecast and historical archive: the sea-level pressure, temperature, humidity, dew point, apparent temperature, wind and gusts, precipitation and cloud cover, any of them but the pressure missing at every hour when the answer leaves it out; the forecast of the same for each hour still to come over the week ahead (`WeatherForecastService`, `WeatherForecast`); and which hours to ask it for (`WeatherGaps`, `BackfillPlan`) |
| `AirQualityHistory` | The hourly air quality at a rough location, from Open-Meteo's air quality API: PM2.5, PM10, ozone, nitrogen dioxide, the US Air Quality Index, and the pollen of alder, birch, grass, mugwort, olive and ragweed where modelled (Europe), each missing where the answer has none; the same air forecast hour by hour for the next five days, which a weather forecast's readings can carry |
| `HistoryBackfill` | Fills the history's missing hours from the weather source, with each hour's air quality: 90 days back the first time, the hour in progress as an estimate fetched again once it has passed, and once more for the hours kept with only their pressure, asking for the air alone where an hour has the weather without it, then when the app opens, every 15 minutes while it's open, and in background refresh, compacting the history after |
| `SampleData` | A synthetic week of pressure and migraines for trying the screens by hand, as `SampleWeek`: the weather's pressure every hour, dropping 10 hPa over the last 12, the barometer's every minute for the last three hours, and three migraines, one as the drop starts |
| `SampleDataDrawer` | The debug drawer's Sample Data entries, `SampleDataPlugin`, in debug builds only: seed the history and the migraine log with a `SampleWeek` ending now, or clear both, each after asking and each running to the end with the drawer closed (iOS) |
| `UsageAnalytics` | How the person uses the app, as typed events through Traffluent: the screens they open, whether they finished or skipped the introduction, the units they pick, and whether they turn sync on or off. Never their pain log, triggers, pressure, location, Health data or risk. Off until they turn it on in the onboarding or Settings, with nothing recorded, kept or queued until then or after they turn it off; sent to PostHog without anything that identifies them, under a random identifier drawn again when they turn it off or start a new one. Each event and property carries its plain words (`EventExplanation`), which Settings shows beside what was sent, and each event PostHog takes is recorded as it was sent |
| `PostHogFlags` | Remote feature flags from PostHog for ExperimentationService, asked for only while the person shares how they use the app, under the same random identifier as usage analytics and with GeoIP off; each flag reads its default before an answer, offline or after a failure, and the flags are forgotten when they stop sharing; each check PostHog answered is recorded in `SharingRecord` |
| `RemoteLogging` | What went wrong in the app, sent to Axiom under the same consent as usage analytics: the app's own log entries at notice level and above (or info or debug, as a remote flag says), read back on the device through OSLogClient, each as the system's log composed its message (a value not logged as public shows as `<private>`) with its subsystem, category, level and time and the app's version, the system's version and the kind of device. Nothing is kept before the person opts in or from before they did, what waits is dropped when they opt out, and a failed send keeps at most a day and 1,000 entries for the next. Each line Axiom takes is recorded as it was sent, with each member's plain words (`SentLogLine`) |
| `SharingRecord` | What Headfront has shared, recorded on the device as each item went out: every usage event and feature flag check PostHog took and every log line Axiom took, as the JSON that was sent, and each export of performance data Axiom took, as the values it held written as JSON, sealed under the data key in a file out of backups and protected until first unlock, kept 30 days, each kind under a cap of its own (2,000 usage events and log lines, 200 exports of performance data, 3,000 flag checks), never synced; read back newest first, exported as JSON and deleted when the person asks |
| `CrashReporting` | Crash reports to Sentry, only while the person shares how they use the app: nothing starts before they opt in, and opting out stops it and deletes the reports kept on the device. A report holds the crash's stack, the app's version, the system's and the kind of device, and nothing else: no user, location, request, breadcrumbs or screenshots (iPhone and iPad; the watch reports none) |
| `CrashReportingDrawer` | The debug drawer's Send a test crash report entry, `CrashReportingPlugin`, in debug builds only: a non-fatal error named by the time it was sent, or a line saying crash reporting is off |
| `Telemetry` | How long the app's own work takes and how often it fails: each stage of the risk, Insights, the weather fill, sync, key sharing and History's forecast reads as a span and a timer, and its failures counted by the kind of error, through Swift's tracing and metrics APIs, carrying only the stage, its outcome, the kind of error, the app's and the system's version and the kind of device |
| `TelemetryExport` | Sends what `Telemetry` records to Axiom over OpenTelemetry's protocol under the same consent as usage analytics: spans and metrics once a minute, nothing recorded before the person opts in, what waits dropped when they opt out, and a failed send keeping at most 1,000 spans and 1,000 points for the next; each export Axiom took is recorded in `SharingRecord` |
| `MedicationEventsDrawer` | The debug drawer's Medication events entry, `MedicationEventsPlugin`, in debug builds only: every medication dose event Apple Health returns for the last 3 days, before the app filters them, with its log status, schedule type and times to the second, each medication named by a letter, never by its name; read again on Refresh (iOS) |
| `UsageAnalyticsDrawer` | The debug drawer's destination for usage analytics, `DebugDrawerDestination`, in debug builds only: each record the person consented to shows in the drawer's Analytics list, with its event's properties and the screen it was tracked on |
| `DesignSystem` | Colors, fonts at the standard iOS sizes, spacing as named relationships scaled with Dynamic Type, and components (a full-width button for a screen's main action and compact ones for the rest, cards, headings, notes, a risk's badge, a screen's one reading, rows of choices, a row of chips that scrolls sideways, the readable width) for light and dark mode, and the name the screens' words give the device, iPhone or iPad (iOS) |
| `TriggerFeature` | `TriggerPicker`, "Anything that came before it?": large toggles for what came before an entry, Home's and History's, each saved as it is tapped (iOS) |
| `PainKindFeature` | `PainKindPicker`, "What kind of pain?": large buttons for each kind, where joint pain is and a name for another kind, which Home logs and History's log changes an entry to (iOS) |
| `AllWeatherChart` | The chart of all the weather, which Home and History draw while the person tries it: pressure, temperature, humidity and air quality as lines over each other, each from its own low to its own high, dashed where forecast, the barometer's where it moved differently, sleep and heart rate variability along the foot when shared in Health, and a mark at each entry; with the key and the words that give the real values, and the pieces History's other charts share with it (iOS) |
| `HomeFeature` | The home screen, `HomeView`, on one iPhone screen at the default text size: the weather's sea-level pressure now in the person's unit over faint contours of its day and the curve of the day, drawn on as it appears (or, while the person tries it, `AllWeatherChart` over the last day and the next), one line with the trend's arrow, its change over three hours and how far the forecast says it rises or falls over the next day and by when, the risk of the person's main kind of pain for the next 24 hours as a badge with one line on why, or until its model can be fitted how many more of it to log, an offer to notify the person when a risk turns high that they can put away, and "Details", which holds the barometer's reading (or the barometer's alone as the figure until the weather's arrives), the change over a day, which of the person's own days the forecast looks like, how sure the risk is and the other kinds' risks; the first barometer reading of each minute recorded into the history with roughly where it was read; and the button that logs the main kind, with a smaller one that logs another kind (scrolled to at the accessibility text sizes), migraines and headaches copied to Health, with Undo for ten seconds after, a question before a probable repeat is logged, and under it what came before the entry, asked with `TriggerPicker` (iOS) |
| `HistoryFeature` | The history screen, `HistoryView`: one chart at a time, picked from a row of chips (the weather's sea-level pressure, the barometer's, the weather's temperature and humidity, and the US Air Quality Index; and, while the person tries it, `AllWeatherChart`, over a key with each one's value that brings lines forward with a tap each), over the past day, week or month, or all of it, picked with a segmented control, the pressure, temperature, humidity and air quality lines going on as a dashed forecast over the next day (or three, for a week), each marking the entries in it, each kind in its own color and symbol with a key under the chart once there is more than migraines, behind a button that hides or shows them, with chips that show one kind alone or all of them; a header over the chart shows its latest value or the moment under a finger (and haptics) or VoiceOver, and once the finger lifts a readout under the periods lists every value, with a button that adds a migraine there after asking when it started (Undo for ten seconds after); then each source's share of the time in at most six ranges of pressure as horizontal bars, closed until opened, and a row that opens the log on a screen of its own: every entry, newest first, each named by its kind (beside its symbol) with what came before it, buttons that change when it started and what kind it was (with `PainKindPicker`), Health's copy following, a button that opens `TriggerPicker` for it in its row (as a migraine added at a moment does under its words), and a button that deletes it, from Health too (iOS) |
| `InsightsFeature` | The insights screen, `InsightsView`: a one-line note that these are patterns, not causes, and not medical advice, with a button that shows how they are worked out; chips that pick a kind of pain; first what the latest episodes shared and a compact card for each, tapped open for the day after; then a card a pattern with how sure it is, how many things were checked, or in three short lines why logged episodes wait and when patterns can start; the Health data the person shares among what is checked; and, closed under their counts, the other signs before the latest episodes, what the person noted before them and the person's own hunches, each counted against their history and the forecast and written in a builder of large buttons (iOS) |
| `SettingsFeature` | The settings screen, `SettingsView`: a short list of rows, each with the setting's value now, each opening its page: the unit every pressure shows in, the unit every temperature shows in, the person's main kind of pain, a button that asks to read the Health data, one that shows Health's list of medications to pick which doses it reads, whether a high risk asks or warns ahead, with how right the day-ahead predictions have been so far, the switch for a notification when the forecast looks like the person's own migraine days (off until turned on), the hours no question goes out in, the switch for usage analytics ("Help improve Headfront", off until turned on) and the record of what it shared, each usage event and log line as it was sent with what each member means, its export as JSON and its deletion, a switch for each feature to try early, off until turned on, buttons that show the onboarding again and its sources, and the credit for the weather and air quality data (iOS) |
| `OnboardingFeature` | The onboarding, `OnboardingView`: how often weather and falling air pressure set off migraines, from the studies cited, what Headfront does, then motion and location access, each explained and asked for (no motion access on a device without a barometer), whether the person will share how they use the app, with "Not now" as plain as yes, then notifications, Health data, medications, the calendar, sync and the main kind of pain; at launch only the pages the person hasn't seen or already decided; `SourcesView`, every study cited with a link to it; Skip on every page (iOS) |
| `RootFeature` | The app's first view, `RootView`: the onboarding until the person has finished or skipped it, then Home, History, Insights and Settings under a bar of four tabs, each a symbol over its name (iOS) |

## Development

Bazel is the only build. Its `BUILD.bazel` files are generated from `scripts/modules.py`.

| Command | Does |
|---|---|
| `just test` | Build and run every test |
| `just modules` | Regenerate every `BUILD.bazel` from `scripts/modules.py` |
| `just docs` | The DocC site into `.build/docs` |
| `just run` | The app in the simulator |
| `just lint` | SwiftLint and a11y-check over every first-party target |
| `just smoke` | The XCUITest smoke tests against the built app |
| `just phone-provision`, `just phone-install`, `just phone-install-release` | The connected iPhone, registered for signing; a debug or optimized build, installed on it once it is unlocked |
| `just record-snapshots` | Every snapshot reference, re-recorded into the workspace |
| `just generate` | An Xcode project from the Bazel graph, in `xcode/` |

`AGENTS.md` describes the layout, the workflow and the house rules; `docs/agents/` holds its
step-by-step how-tos, and `docs/agents/modules/` what each module does in detail.

## License

GPL-3.0, with an exception that lets the app ship through the App Store and TestFlight. See
`LICENSE` and `APP_STORE_EXCEPTION.md`.
