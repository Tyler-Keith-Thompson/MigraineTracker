# MigraineTracker: notes for coding agents

MigraineTracker is an iPhone app for people whose migraines follow changes in barometric
pressure (the owner's father and wife to start with). It records the pressure where the person
is and keeps a long history of it, from the iPhone's sensors (the barometer above all) and from
national weather sources, US-only for now, with other countries when their data is easy to get.
The person logs a migraine with one tap, and a model trained on the device from their own history
predicts when the next one is likely. It optimizes for being easy to read and use: big buttons,
large text, dark mode. The history shows as a histogram and the pressure around them as a map.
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
Sources/BarometerService/        The barometer: a @Mockable protocol, its _BarometerService, a Factory; isAvailable, whether the device has one (none on an iPad, whose readings() end unavailable before their first); its motion authorization, and the request that asks by starting the barometer until the first reading or a refusal; PressureReading, every source's reading, which carries the hour's WeatherConditions (temperature, humidity, dew point, apparent temperature, wind, gusts, precipitation, cloud cover, each optional) and AirQuality (PM2.5, PM10, ozone, NO2, US AQI and six pollens, each optional; one with none is still an answer) and the ground's elevation when it comes from the weather source, and when the fill retrieved it (retrievedAt; nil for the barometer's and for weather kept before readings carried it): a weather reading retrieved before its hour ended is provisional (isProvisional), an estimate, settled otherwise or with no time; supersedes(_:) and removingSuperseded(), the rule every reader of the weather series shares: of one source's readings at one moment, a settled one over a provisional one, then the later retrieval; PressureSource, the barometer, the weather source, or the weather source's forecast for an hour still to come (`.forecast`), which no series read from the history holds
Sources/Onboarding/              OnboardingRecord: a @Mockable record over UserDefaults of whether the person finished or skipped the onboarding
Sources/PressureUnits/           The unit pressure is shown in: a @Mockable preference over UserDefaults that tells each pick to its unitUpdates() readers, and the format styles every screen writes a pressure and a change in it with; TemperatureUnitPreference, the same shape for °F or °C, the region's until a pick
Sources/PressureTrend/           PressureTendency: the 3- and 24-hour changes in one series of readings (an hour's estimate passed over once a reading supersedes it) and whether that's rising, steady or falling (pure, no IO)
Sources/PressureHistogramModule/ PressureHistogram: how often one source's readings stood in each pressure range, superseded readings left out, thinned to one an hour (weather) or a minute (barometer), in the person's unit (pure, no IO)
Sources/PressureTimelineModule/ PressureTimeline: one source's history as a line, superseded readings left out (as in each line here), the mean in each bucket of time (an hour summed up weighed by its count), at most 500 points, split into segments at gaps, in the person's unit; ConditionTimeline, the weather's temperature or relative humidity, or the US AQI the weather readings carry, as a line the same way (unweighted hourly means, implausible values dropped); PressureMoments, the moments the lines share for selecting (buckets of the widest timeline, each with every source's mean, its change over 3 hours, each condition's mean, the migraines that started in it and whether a line breaks in it), and TimelineScrub, the selection (idle, scrubbing, held) and the pulse of haptics it calls for, which only a finger moving into another moment advances; BackdatedStart, the start a migraine added at a moment takes (the moment's start up to an hour long, its middle past that, rounded down to the minute), held between the period's start and now, and the migraine logged nearest it within an hour (pure, no IO)
Sources/EnvelopeEncryption/      The data keys health records are sealed with (AES-256-GCM, each named by an identifier, the HMAC of a label under it): a @Mockable DataKeyStore over a @Mockable Keychain seam (ThisDeviceOnly items) holding a DataKeyring, every key this device holds, each wrapped to its own X-Wing key (one Keychain item a key, up to 64), the current one, which new records are sealed with, the smallest identifier, so every device holding the same keys picks the same; dataKey(identifiedBy:) for a record sealed under another; keep(_:) for a key another device sent, and unwrap(_:authenticating:) for its envelope (X-Wing HPKE to this device's key, bound to what it names, a version byte first); makeDataKey(for:), whose DataKeyCreationGate.Purpose says who asks: while key sharing looks for another device's key the gate is held, and a key for the app's own records (.background) waits on it (awaitingSharedKey) while one for an entry the person logs (.personLogged) is made at once and joins the others' once the devices share; DataKeyError
Sources/KeySharing/              The data keys shared between the person's devices through their private CloudKit database, only ever as X-Wing envelopes: a @Mockable DataKeySharing whose run() (one pass, one at a time through a SerialTaskQueue, idempotent, at most 15 seconds on Container.keySharingClock, then timedOut; cancelling the run cancels the pass, which throws CancellationError, and a queued pass never runs; a timeout or a cancellation leaves the creation gate as it was) publishes this device's X-Wing public key as a Device record named by its hash in the zone "Keys", keeps every envelope addressed to it, wraps every key it holds for each device that lacks it (a WrappedKey record per key and device, bound to both), makes the first key only with no zone, or one with none, and never while the zone holds an envelope (it waits for its own, its creation gate held); a tampered or misaddressed envelope throws envelopeRejected and is never kept; with no iCloud account, localOnly and today's key alone; over a @Mockable KeySharingDatabase seam whose calls return units of work (CKContainer iCloud.io.github.tyler-keith-thompson.migrainetracker, the private database), every CloudKit failure a KeySharingError (networkFailure, quotaExceeded, notAuthenticated, zoneMissing, cancelled, timedOut, failure)
Sources/PressureHistory/         The readings kept on the device, never a forecast (append refuses a list holding one, whole, with forecastNotKept, before the store opens; sealed source code 3 is the forecast's, unwritten), the module keeping its name though the weather source's readings carry the rest of the hour's weather and its air quality too: a @Mockable store, in memory or on disk, each reading sealed in one fixed-length layout whatever it holds (layout 5, 210 bytes; layout 4's, from before the time of retrieval, open with none, layout 3's, from before the elevation, with neither, layout 2's, from before the air quality, with none of the three, layout 1's, from before the conditions, with none of the four), read in pages of a day (a read, compaction or sync call on a history that holds nothing, with no key held, answers as an empty one and makes no key; append still waits on the creation gate), and compacted to one reading a minute (a settled reading kept over an estimate, then the later retrieval, then one with conditions over one without, then one with air quality over one without, and last one with an elevation over one without) and, past 90 days, hourly summaries of the barometer's; each record and summary also keeps, in the clear, a random syncName and whether the person's other devices hold it (synced), which the sync calls read and set: unsyncedRecords(limit:) (readings first, naming a record kept before records had names), markSynced(_:) (by name, as a reading never changes once kept), receive(_:) (PressureHistoryRecord, each kept once by name, every key checked first, wrongDataKey keeping none; one held here by name and kind marked synced, as iCloud holds it, so turning the sync off and on sends none of those again; a summary of an hour holding barometer readings or a summary here already passed over, and a barometer reading of an hour holding a summary here already, so no reading counts twice, leaving this device's own records of the hour as they were) and markAllUnsynced(). Two calls handle readings sealed under a key this device doesn't hold, which no call can open: holdsRecordsUnderMissingKeys() says whether there are any, and once there are none (a key shared since) it forgets the missingDataKey or wrongDataKey it remembered, so the next read opens; removeRecordsUnderMissingKeys() deletes them on the device alone, never in iCloud or the sync's inbox, then opens the store under the key it holds, or makes one at once as .personLogged even while the creation gate is held. Until then the file is left as it is. OncePerMinute, the recorder's cap
Sources/MigraineLog/             The migraines and other pain logged on the device: a @Mockable store, in memory or on disk, that keeps, reads and removes them (the first entry kept makes the data key even while key sharing holds the creation gate, as the person logged it; any other call on a log that holds nothing, with no key held, answers as an empty log, entryNotFound for a removal or a trigger change, and makes none), changes an entry's triggers in place by identifier (updateTriggers(of:to:), every other field as stored, entryNotFound for one it doesn't hold), and the clock it dates them by; holdsRecordsUnderMissingKeys() and removeRecordsUnderMissingKeys(), as the pressure history has them, for entries and tombstones sealed under a key this device doesn't hold (a removal leaves no tombstone, so other devices hear nothing of it); each entry's PainKind (migraine, headache, joint pain with an optional JointLocation, back pain, or other with a PainName, trimmed, 1 to 64 UTF-8 bytes, InvalidPainName otherwise) and Triggers (a set of Trigger: poor sleep, stress, alcohol, caffeine, skipped meal, period, bright light or screens, strong smell; and one optional TriggerName for Other, PainName's rules, InvalidTriggerName otherwise; empty by default, with their words), sealed in layout 4 (177 bytes: layout 3's 168, then when it last changed, sealed (a Double since 2001), and whether it is a tombstone; layout 3's 168 bytes, layout 2's 102 read with no triggers and layout 1's 35 as a migraine with none, each with no time of change, which any change beats); remove(_:) leaves a tombstone of the same sealed length that no read returns, so a deleted entry doesn't come back from another device; each record keeps a random syncName and synced in the clear, read and set by unsyncedRecords(limit:), markSynced(_:), receive(_:) (MigraineLogRecord; LastWriterWins per entry: a tombstone over any version, then the later change, then the plaintext that sorts later, so every device settles alike; a version that loses here stays unsynced and goes out again) and markAllUnsynced(), Codable by name, and its words (name, title, firstPerson, counted, counted(more:), plural); PainKind.Category, the kind a risk model is fitted for (joint pain anywhere one, an other name compared case-folded with whitespace removed, Codable as its kind) and PainKind.Category.present(in:), the categories a list of entries holds, sorted; PainKindFilter (all, or only one category), which entries a screen shows, its choices(among:) (none below two categories) and resolved(among:) (all once its category is gone); MainPainKindPreference, a @Mockable preference over UserDefaults for the kind the one-tap buttons log (migraine until a pick), in this module because every reader already imports the log
Sources/CloudSync/               The pressure history and the pain log kept the same on the person's devices through their private CloudKit database (CKSyncEngine, zone "Records", container iCloud.io.github.tyler-keith-thompson.migrainetracker): a @Mockable DeviceSync (Container.deviceSync, .cached) whose run() (one pass, one at a time through a SerialTaskQueue, cancellable; a queued pass cancelled never runs) and setEnabled(_:) (queued to run to its end whatever its caller does, whose cancellation stops only the wait; off cancels the passes running and queued at once) yield a SyncStatus (off, waitingForKey, syncing, noAccount, notSyncing(SyncProblem: iCloudFull, offline, otherAccount, restricted, unavailable)), status, where the last pass this launch left it, and statusUpdates(), each status as its pass ends, which Settings follows; a pass waits for a data key, adopts the iCloud account the first time (every record marked unsynced for it), never syncs with another account until Settings turns it off and on, fetches (the engine's state written only in the same write as the records it covers, which join the state's inbox before a store takes them in, and only after a deleted zone's records are marked unsynced; a send hands back what the engine fetched on its own meanwhile the same way), keeps what it reads in the stores and sends what they hold unsynced in rounds of 400; each CloudRecord is the store's sealed bytes with its kind, that kind's layout and its hour sealed again beside them under the key it names, padded to 320-byte blocks (SyncEnvelope, bound to its name and the envelope's layout), only the random name, the envelope's layout and the key's identifier in the clear, the same for every kind (iCloud's own record timestamps stay visible); a record in an envelope, or of a kind or layout, a later version writes, or under a key not yet held, waits in the inbox, one that doesn't open under a key held is dropped; a reading iCloud already holds counts as sent, an entry's conflict is merged by the log's LastWriterWins; the CloudKit system fields (name, zone, type, change tag, iCloud's timestamps, no health data) of each pain-log entry's record are kept between launches, never a reading's or summary's, which never change, so the first change of a synced entry after a relaunch goes in place of iCloud's version on its first send; each is updated as a fetch or send learns it, forgotten when iCloud no longer holds the record, and all are forgotten when the zone is deleted or an account is taken or changes; a deleted zone sends everything again; an account change mid-pass stops the engine and starts the pass again; over a @Mockable package RecordSync seam (_RecordSync over CKSyncEngine, automaticallySync, its events collected in SyncEngineEvents under a Mutex, any engine's but the current one's passed over), every CloudKit failure a RecordSyncError; the state (on, the account, the engine's state, the inbox, the entries' system fields; a field missing from an earlier version's file reads as empty) in a @Mockable SyncStateStore, in memory or a file (Container.syncStateFile, complete until first unlock, out of backups)
Sources/WatchTransfer/           What travels between the watch and the iPhone over a @Mockable WatchSession seam (WCSession: transferUserInfo and the application context). Migraines: MigraineSender keeps each, of the kind the button logs, in the watch's own sealed log, offers Undo for ten seconds on its clock and sends it only once kept, resending a failed transfer with backoff and what is left at launch (but not what is still outstanding), removing it only once the iPhone's MigraineReceipt arrives; MigraineReceiver keeps each in the iPhone's log once, by identifier (with no triggers, so one received again leaves those the iPhone gave it), remembering every identifier received (ReceivedMigraineIDs, a file on disk) so a deleted one doesn't come back, and sends the receipt only once kept; ActivationGate, which transfers wait on and a later activation reopens; and the user info a migraine and a receipt travel in. Pressure: BarometerRecorder (watch) sends the barometer's first reading a minute, across recordings, in PressureReadingBatch transfers of ten, not stored on the watch; WatchInbox (iPhone) is the one reader of what arrives and routes by key, a batch to PressureReadingReceiver, which appends to the history what it doesn't already hold (same .barometer series as the iPhone's), anything else to MigraineReceiver; PressureReportSender (iPhone) puts the newest weather reading (an hour's settled reading over its estimate), its 3-hour change, the unit, the RiskLevel of the person's main kind of pain (optional: a report without it reads as no risk; the last one kept while that kind's risk is unavailable) and that main PainKind (absent reads as migraine) in the application context after each fill, each unit or main kind picked and each risk worked out, and PressureReportReceiver (watch) keeps the newest PressureReport for the screen; PressureReportKeeper (watch) keeps each in the PressureReportStore (@Mockable: in memory, or one Keychain item in the group the widget extension shares, over the @Mockable SharedKeychain seam, which names the group with the prefix of the process's own default group) and asks the complications to reload through the @Mockable TimelineReloader (WidgetCenter)
Sources/WatchHomeFeature/        The watch's one screen, WatchHomeView: the iPhone's PressureReport in large type (its age once over three hours), the watch barometer's reading under it, recorded while the app is in front, and the log button for the report's main kind (migraine before a report) with Undo; tested in the watch simulator, hosted (watchOS, outside the umbrella)
Sources/PressureWidgetFeature/   PressureWidget, the watch's complications and Smart Stack widget: the stored report's trend in large type and the migraine risk, its age once over three hours, "--" before any report, one VoiceOver sentence a face; the words and the timeline are pure and tested on the Mac too, the corner face in the watch simulator (hostless), and the circular, rectangular and inline faces snapshotted in the iOS simulator (PressureWidgetFeatureSnapshotTests), as swift-snapshot-testing draws no images on watchOS (outside the umbrella)
Sources/CalendarService/         How busy each day of the person's calendar is: CalendarLoad (each day's booked hours, the union of its timed events clipped to the day, and its timed and all-day counts, from CalendarEvent's start, end and all-day flag alone), CalendarDay, CalendarAccess (a restriction such as Screen Time told apart from a refusal), a @Mockable CalendarService (access, requestAccess(), load(in:calendar:), nil without access, read a month a call with a cancellation check before each) over a @Mockable package CalendarEventStore seam (EKEventStore, full access, iOS alone, each read on a dispatch queue of its own, off the cooperative pool; refused and empty elsewhere), nothing stored
Sources/TrainingSetModule/       TrainingSet: one TrainingExample per whole UTC hour with a weather reading (superseded readings left out, so an hour's settled reading counts over its estimate), each series' level and 1/3/6/12/24-hour changes in hPa (the barometer's often missing, never filled), and the weather's eight conditions, read like its pressure, in °C, %, km/h (each one's 3/6/12/24-hour changes, not its level) and mm (the precipitation's hour and its 3/6/12/24-hour totals), and the eleven air quality values (µg/m³, the index, grains/m³; each one's level and 24-hour change), each missing where no reading gave it; then the context, worked out on the device in the Calendar it is given (GMT by default): TimeFeatures (the hour and weekday on circles, the weekend, and a PublicHolidays rule set's holiday, US federal alone, missing without one; PublicHolidays.known(in:) the rule set of a locale's region, nil outside the US, which the risk service and Insights both use), DaylightFeatures (day length, sunrise and sunset from the NOAA solar equations at the hour's location, nil sunrise and sunset in a polar day or night), TravelFeatures from a LocationTrack of the recorded locations (a forecast's never) (the solar-time shift over 24 and 72 hours, 0 under 2 hours, and the weather elevation's change over 24 hours, 0 under 500 m, a weather reading without a height taking the lowest another at the same location gives, each missing without locations) and ScheduleFeatures (the CalendarLoad's day and next day, missing when not read), and HealthFeatures from the HealthSamples it is given (none by default, when every one is missing), only samples a prediction at the hour could have read (a measurement from its end, a day's or a moment's record from its start; TrainingSet.healthLookBack, 62 days, the span to read before the first hour): last day's sleep hours (overlaps counted once), the latest heart rate variability, resting heart rate, respiratory rate, oxygen saturation and wrist temperature in the day and their change from the day before, the day's steps, exercise, daylight, caffeine, drinks and water summed and its audio exposure averaged, whether a flow started today (in the Calendar), the days since a period started (up to 60), the latest valence and each symptom's count; ForecastFeatures, what follows the hour: the weather pressure's change over the next 6, 12 and 24 hours and its low over the next 24 (LowAhead: the change to it and how many hours away, missing unless every hour has a pressure), and the temperature's and humidity's changes over the next 6, 12 and 24 (ChangesAhead), read from the history where it holds the hour and from the `.forecast` readings passed in (`forecast:`) where it doesn't, so the hour of now reads the forecast; labelled with whether a migraine started in the horizon after (pure, no IO)
Sources/MigrainePrediction/      BayesianLogisticRegression (a Laplace approximation: the MAP found by Newton's method over a Cholesky factor, each step halved until the log posterior is finite and doesn't fall, the fit ending where it stands when none down to a millionth does, notFinite when the mode or the precision isn't finite, the posterior's precision kept as a packed triangle; weak Gaussian priors on the standardised features from one table, FeaturePrior, falls in pressure, temperature drops and humidity rises nudged towards more risk, everything else centred on zero; each hour's likelihood tempered by 1/24, as neighbouring hours share a label; the features of a FeatureSet standardised and held to 5 deviations with a missing indicator for each, any number that didn't vary in training held at 0; at least 24 hours and both labels to fit, TrainingError otherwise; deterministic, Codable, a stored model of another set or width refused with FeatureCountMismatch), MigrainePredictor, the fitted model or InsufficientData (no entry of the kind yet, migrainesNeeded 1; loggingTooRecent when the fit fails for too few hours or one label and every trainable hour, at least one, is before a migraine and less than a day past the logging's start; or too few hours) and no risk at all until it fits; `trainable(_:loggingStart:)`, the examples a model learns from: every hour from the logging's start (the start of the earliest entry of any kind) and, before it, only an hour a migraine followed, since a day before the person began logging says nothing; the FeatureSet MigrainePredictor picks (the pressure's 22 numbers, its past, the barometer's and what follows the hour, until 30 migraines, then the conditions' 33, the air quality's 22, the context's 19 and Health's 26 too, 122 in all, so a model kept with any other width is refused and fitted again), MigraineRisk (the probit-approximated mean of the posterior's risk, its median σ(μ), its 80% interval, the usual chance (the training hours' share with a migraine after), its RiskLevel, its RiskCertainty and the MigraineMatch the risk service gives it with matching(_:), cannotCompareYet until then), RiskLevel, the median's against the usual chance (moderate from twice its odds, high from four times), so unfamiliar weather's wide interval doesn't raise it, RiskCertainty from the interval's spread in odds (strong pattern within 3 times, some evidence within 6, early sign within 12, too early to tell past that), RiskAssessment (a risk, insufficient data, no recent weather or unavailable), RiskAssessments, each kind's RiskAssessment, generic over the kind so this module needn't know PainKind (a kind not in it reads as 1 more needed), MigraineMatch, whether the window now (the weather's pressure, temperature and humidity changes over the last 3 to 24 hours and the next 6 to 24, and the pressure's low ahead, WindowFeature) looks like an episode's window more than that episode's ordinary days do (the same clock hour on the 90 days before and the days after, each whole window at or after the logging's start, before now and more than a day from every episode; each feature standardised by their spread; every distance, now's and each day's, the root mean square over the same features, those now's window, the episode's and the spread all hold, at least 3, a day missing one not compared; a match when fewer than 5% of them divided by the number of episodes compared (Bonferroni) are as close; an episode with fewer than 3 ordinary days isn't compared, and cannotCompareYet when none is), with MatchComparison (comparesForecast, whether a feature of the day ahead, WindowFeature.isAhead, was compared), EpisodeMatch (its features and episodesCompared) and up to 3 MatchDrivers (features standing a deviation out the same way in both windows), and HighRiskAlert, the once-a-day rule for the high risk and, in the same record (lastMatched, lastMatchSent; a record kept without them reads as never matched), for the forecast match: isMatchDue when the match turns true and none was sent in the last 24 hours (pure, no IO)
Sources/InsightsModule/          Insights: what came before one kind's episodes more often than on ordinary days, by a symmetric bidirectional case-crossover (each episode's hour against the same hour and weekday in pairs of weeks, one to four weeks before and as many after, a pair used only when both its hours answer for the event and neither is within 24 hours of another episode) over 19 named Exposure events from a TrainingSet's features (the weather's pressure falling or rising 6 hPa over a day or falling 3 in 3 hours, the barometer's 3 hPa in 3 hours either way, temperature 5 °C over a day either way, humidity up 20 points, gusts up 20 km/h over 12 hours, 10 mm of rain over a day, US AQI 101, PM2.5 35.5, ozone 140 µg/m³, pollen 50 grains/m³, a 2-hour time zone shift over 3 days, 500 m up or down in a day, 6 hours booked today or tomorrow, a public holiday; each with its Source), each a ConditionalOddsRatio (the exact conditional estimate, its exact 95% interval and one-sided p-value against odds above 1 over the matched sets, the exact distribution worked out once as logarithms and tilted for each odds ratio a bisection to 1e-12 tries) kept only past Benjamini-Hochberg at 0.10 over the events with data, strongest first by Certainty, then the interval's lower end, then Exposure's order, each Pattern with its counts and a Certainty (strong pattern from 20 episodes and a lower end of 2, some evidence from 10 and a lower end above 1, else an early sign); PatternSearch, below 5 episodes the design can use (an example at the episode's hour and at both hours of a pair, so not one older than the examples, without data around it or from the last week) their EpisodeCounts (usable; the moment each episode waiting for its week after can be used, from the `now` Insights is given; how many have no weather at their hour; how many can never be compared (incomparable) and, of those, how many another episode came within a day of a pair's hours (crowded); an episode or a week after it later than the latest example waiting for the history to reach it, usable from `now` at the earliest, rather than counting as without weather or incomparable; moreToLog, 5 less the usable and the waiting; patternsStart, when the last of those needed can be used), else how many events were checked and the patterns; one EarlyLook from the first episode (Certainty.tooEarlyToTell, below early sign) over the latest 3 episodes with weather at their hour and an event with a rate before it, none within 24 hours of one already picked (every episode below 5 usable, only those waiting from then), each event that came before one of them or more and before under a quarter of the ordinary days pooled before them (OrdinaryHours: the hours of the 90 days before each, none within a day of an episode of the kind, grouped by day in the Calendar Insights is given, a day counted once and exposed when one of its hours is, at least 7 days with an answer) as an EarlySign with the episodes it came before and its BaseRate, most episodes first, then rarest, then Exposure's order, 3 at most, none when nothing rare did; WeatherAround, for each of the early look's episodes, its EpisodeWeather (the pressure at the logged hour; each QuantityChange, the largest change of the pressure over 12 hours and of the temperature and humidity over 6 ending at any hour from the logged one through 8 hours after, the window the summary reads, each with its BaseRate, the ordinary days of the same clock hour in the 90 days before whose largest change the same way over the same window went as far, an ordinary day's window from logging's start on and none within a day of an episode, none for a change under 1 hPa, 2 °C or 5 points (steady); and its LowAhead over the 24 hours after), and a WeatherSummary of what the latest episodes shared: each SharedChange (the pressure falling 1 hPa over 12 hours, the temperature dropping 2 °C or the humidity rising 5 points over 6, from the logged hour through 8 hours after, around more than half of them) with its typical size and its rate, rare below 1 in 4 and common from 1 in 2, whatever it is; how many saw all three within the same 6 hours; the SharedLow, only when the pressure fell a further 1 hPa or more to a settled low after most of them (LowAhead.isNotable), so the twice-daily tide doesn't count; the NearMiss, the latest ordinary day that matched in part, what it missed; and checked, the events the look rated, early-look-only as they need windows after the logged time. Insights.loggingStart(of:), the start of the earliest entry of any kind: an hour before it is unknown, never ordinary, so neither an ordinary day nor a near miss, and a case-crossover pair whose week before predates it is left out (tooSoonAfterLoggingBegan, counted in incomparable); and the TriggerCounts the person noted, plain counts; Insights throws CancellationError between events, between the episodes tried for the early look and every 16 bisection steps once its task is cancelled (pure, no IO)
Sources/MigraineRiskService/    MigraineRiskService: the RiskAssessments of each PainKind.Category in the log, now and after each fill, each risk carrying its kind's MigraineMatch (the year's training read, weather only, from the logging's start, compared with the hour now) (risks(), run(after:), and assessment() for a background refresh to await), every one through one SerialTaskQueue, each kind's from its own model fitted to its own entries alone, in Container.migraineRiskCalendar (the person's autoupdating calendar; its locale's region picks the holidays through PublicHolidays.known(in:), US federal alone) with the calendar's load read from CalendarService and the Health data from HealthService (once for every kind's model, once for the risks; a failed read left out, and a model fitted without it not kept, so the next risk fits again; a cancelled one stops the risk) as each model is fitted and each risk worked out, never kept (none while refused or not asked), fitted again when the hour moves, that kind's count changes, the one kept still asks for migraines already logged, or the one kept was fitted to other features (a StoredMigraineModel read without its predictor, its alert record kept, as is one an earlier version kept with the general rule), each kind's model learning from the hours since the earliest entry of any kind (MigrainePredictor.trainable), the training read reaching a day past its hours so the last of them have what followed, no risk and no notification for a kind before its model fits, which it does from the kind's first entry (RiskAssessment.insufficientData, said before the weather is read), every kind's model kept in a @Mockable MigraineModelStore as one sealed file of kind and model pairs (StoredMigraineModels; a file of one model from an earlier version reads as the migraine's, alert record kept; a kind with no entries left is dropped; nothing kept while a kind's record can't be read) sealed with EnvelopeEncryption (in memory, or a protected file), and a local notification naming the kind ("High joint pain risk") over a @Mockable LocalNotifications seam (UNUserNotificationCenter) when a kind's risk turns high, once a day at most for each kind, by an alert record kept with its model and remembered in memory (none of any kind sent while a kind's record can't be read for now); the hour now carries the next days' weather from WeatherForecastService at the last known location (left out, logged at notice, without a location, when the forecast fails, or when it doesn't answer within 10 seconds on Container.migraineRiskClock; a cancelled read stops the risk); while the person has turned on MatchNotificationPreference (@Mockable, over UserDefaults, off until turned on; turnOn() keeps it on at once and returns the work that asks to allow notifications), "The forecast looks like your migraine days" when a kind's match turns true, once a day at most for each kind, by the same alert record, which records no match while it is off, so turning it on tells of a match already showing
Sources/SampleData/              SampleWeek: a synthetic week of pressure (hourly weather dropping over its last 12 hours, the barometer's last three hours by the minute) and three migraines, drawn from a seed, the weather readings with empty WeatherConditions and AirQuality so the fill leaves their hours alone (pure, no IO)
Sources/SampleDataDrawer/        SampleDataPlugin: the debug drawer's entries that seed the history and the migraine log with a SampleWeek, or clear both, each after asking, through a SampleDataModel whose jobs outlive the drawer; linked into debug builds only (iOS)
Sources/UsageAnalyticsDrawer/    DebugDrawerDestination: the AnalyticsDestination debug builds register, which shows each record in the debug drawer's Analytics plugin with its event's properties and the screen it was tracked on; linked into debug builds only
Sources/UsageAnalytics/          How the person uses the app, through Traffluent: a @Mockable AnalyticsClient (Container.analyticsClient, .cached) whose tracker every view tracks through (the app sets it at the root with .tracker(_:) and bootstraps it), isGranted, off until the person opts in (a Bool in Container.analyticsDefaults), and setGranted(_:), which keeps the choice and grants or denies Traffluent's analytics category at once, both under one Mutex so they never disagree; every other category is denied and none is ever undecided, so nothing is held in memory before a decision; denying drops what the tracker holds, and Traffluent's delivery leaves out whatever it had let through and not yet handed to the destination, even once granted again, so the store forgets it; synchronize(), which the app calls as it goes to the background, writes what was tracked to the store and flushes it to storage; records wait in Container.analyticsRecordStore (.cached; in memory by default; the app registers Traffluent's SegmentStore) and go a record at a time, through AnalyticsDestinationAdapter, to a @Mockable AnalyticsDestination (Container.analyticsDestination; NullDestination, which keeps nothing, by default); the events, usage alone and never health data: OnboardingEnded (finished or skipped), PressureUnitPicked, TemperatureUnitPicked, SyncSwitched, Traffluent's ScreenViewed by ScreenName (Home, History, Insights, Settings, Onboarding) and its sessions; TrackingPlanTests pins every event and property linked
Sources/DesignSystem/            Color and font tokens for light and dark mode and Dynamic Type, a chart marker color for each kind of pain, and readableContentWidth(), which holds a view to the width a line reads well at (672 points at the default text size, scaled with it) in a regular width, a full-screen iPad's, and changes nothing in a compact one; and the environment's deviceName, what every screen's words call the device ("iPhone", or "iPad" from UIUserInterfaceIdiom.deviceName), which RootView sets and the words take as a parameter (iOS)
Sources/TriggerFeature/          TriggerPicker, the question Home and History ask once an entry is logged, "Anything that came before it?": a grid of large toggles (two columns, one at the accessibility text sizes), one a Trigger and Other, which asks for a short name, each saved on the entry as it is tapped through the TriggerSelection its screen holds and runs, off while a save runs, "That wasn't saved. Try again." when one fails; tested through Home's and History's view and snapshot tests (iOS)
Sources/HealthService/           Migraines in Apple Health: a @Mockable service over a @Mockable HKHealthStore seam that saves each migraine or headache as a headache (any other kind of pain never), deletes it, and reads other apps' headaches back (not the app's own); and the Health data predictions may learn from, each a HealthDataType (sleep, heart rate variability, resting heart rate, respiratory rate, oxygen saturation, wrist temperature, steps, exercise time, environmental audio exposure, time in daylight, menstrual flow, caffeine, alcoholic drinks, water, State of Mind valence, and nausea, dizziness, fatigue, appetite changes and mood changes), asked for in one HealthKit sheet (requestFeatureAuthorization()), featureAccess() saying whether it was (unavailable under a restriction, not requested when HealthKit says the person wasn't asked), and read by healthSamples(in:) as HealthSamples (quantities in hourly statistics, categories and moods as samples, each kind's HealthSample a start, an end and a value) one kind after another, checking for cancellation before each, only once it was, empty before then, on a device without Health data or under a restriction and for a kind refused; every failure a HealthServiceError (cannotAuthorize from featureAccess(), cannotRead from healthSamples(in:)), and a HealthKit query cancelled with its task (Foundation's user-cancelled error) a CancellationError; all optional
Sources/MigraineLogging/         Logging a migraine with Undo, shared by Home and History: MigraineLogState (ready, saving, logged with Undo, kept, removing, removed, notRemoved, failed), its compareExchange, outcome(log:health:unkept:queue:undoClock:), leave (a screen going away keeps the migraine Undo was offered for, copies it to Health at once and comes back ready) and abandon (a save's end the screen doesn't show keeps its migraine the same way), the work each state waits on (the save and the removal in tasks of their own, Undo's ten seconds on the screen's clock, the copy to Health once kept); UnkeptMigraines, the app's one record (Container.unkeptMigraines, a Mutex'd set) of the migraines any screen is still saving or offering Undo for, or kept but not yet written, which no catch-up copies, and whose removal by a write's own job is what lets it write, so each is written once; and HealthSync, every write to Health on the shared queue (keep, asking the first time; save; catchUp; delete), each leaving out every kind but migraine and headache; removed, notRemoved and failed carry their entry, so the words name its kind; MigraineLogState.taggable, the entry whose triggers a screen offers (logged or kept); and TriggerSelection (saved, saving, notSaved), where one entry's triggers stand on a screen, apart from MigraineLogState so a change doesn't restart Undo's wait, its choosing(_:) (refused while saving), compareExchange and outcome(log:), the save in a task of its own
Sources/LocationService/         Roughly where the person is: a @Mockable service over Core Location, a Factory
Sources/WeatherHistory/          The weather source's hourly weather (Open-Meteo, over RESTService): a @Mockable service asking for the sea-level pressure and eight more variables in fixed units (°C, %, km/h, mm), carrying the answer's elevation on each reading (none when it isn't a number), checking the units of the series the answer holds, each value but the pressure optional an hour and a series the answer leaves out nil at every hour; WeatherForecastService (@Mockable, Container.weatherForecastService, the same transport, query, decoding and WeatherHistoryError translation): hourlyForecast(at:from:), a WeatherForecast of .forecast readings for each hour from the one holding `now` through Open-Meteo's seven forecast days (forecast_days=7, GMT), each hour without a pressure left out; and the pure WeatherGaps and BackfillPlan that say which hours to ask for
Sources/AirQualityHistory/       The air quality source's hourly air (Open-Meteo's air quality API, over RESTService): a @Mockable service asking for PM2.5, PM10, ozone, NO2, US AQI and six pollens at a rough location (two decimals), checking each series' unit (μg/m³ or µg/m³, USAQI, grains/m³) and length, a value or series the answer leaves out nil, an hour of nothing an empty AirQuality
Sources/HistoryBackfill/         WeatherFill, which fills the history's missing hours from WeatherHistory at the last known location, with one request to AirQualityHistory at the same time for its own gaps (the hours the weather is asked for, the hours held with conditions but no air quality, and, while the last two days hold no air quality at all, the 90 days before them, read only once it answers), at most 90 days back; each weather reading carries its hour's air and when the fill retrieved it, the hour in progress kept as an estimate (provisional), which holds its hour only until the hour ends: then the hour is missing again, weather and air, until a settled reading holds it for good, and compaction keeps that one, so no reading is deleted before its replacement is kept; each hour held without it gets one copy of its weather reading carrying the air, which compaction keeps, and an hour the answer leaves out an empty AirQuality, so it isn't asked again; a failed air request stores nothing for the air and fails nothing (an hour held only by a weather reading without conditions counts as missing, so the first fill after the app began asking for them goes back 90 days once more, and while the last two days hold only such readings it asks for all 90 without reading the days before), and WeatherFillSchedule, its triggers (foreground, every 15 minutes, background refresh), which also compacts the history after the first fill in the foreground and after each background one, and in each background refresh awaits the work the app gives it before the fill (key sharing), fills unless the refresh's time has already run out, then awaits the work it gives it after (the migraine risk) before telling the system it is done
Sources/HomeFeature/             The home screen, HomeView: the weather's sea-level pressure now in the person's unit with the barometer's under it (named by deviceName: "Here, by your phone's barometer", or "your iPad's" on an iPad; the barometer's alone until a weather reading exists; the weather's alone, with no line about it, on a device with no barometer such as an iPad, and nothing recorded, "Waiting for the weather" there until the history holds a weather reading; a line saying so while motion access is off; "Reading the air pressure" before any reading, promising no barometer), in a regular width (a full-screen iPad) the risk beside the pressure rather than under it and the words, panels and buttons held to the readable width (Split View and Slide Over are compact and stack as an iPhone does), the first barometer reading of each minute recorded with its location while it shows, the trend from the weather source's readings alone, updated as the fill stores them, the risk of the main kind in large type (MigraineRiskView; under the level, the reason: MigraineMatchSentence, which days of the person's own the forecast looks like and what they share, the pressure's sizes in the person's unit and the temperature and humidity in words ("The forecast looks like the days of your 2 migraines: pressure falling 0.35 inHg to a low within a day, temperature dropping over the next 6 hours."), "Nothing in the forecast looks like your migraine days.", "The last day looks like …" and "Nothing in the last day …" when the forecast couldn't be read (MatchComparison.comparesForecast), or that Headfront needs a few more days of logging to compare, then "How sure: too early to tell; 2 migraines are not a pattern yet." from the risk's certainty; before its model fits, "Log your first migraine and Headfront will start estimating your risk." in its place, or "Headfront will start estimating your risk a day after you started logging." under the section's name while the logging is under a day old (KindRiskLabel: "Your headache risk shows a day after you started logging."), under it a smaller KindRiskLabel line for each other kind logged, in kind order, its level or how many more to log, and an offer of notifications under the first risk while the person hasn't been asked; its state in an @Observable MigraineRiskModel, which ViewInspector reads live, as it can't a child view's @State), and the button that logs the person's main kind of pain (MainPainKindPreference: "I have a migraine", "I have joint pain"), with "Log another kind of pain" under it (at the end of what scrolls at the accessibility text sizes, so the pinned area keeps to the one-tap button), which opens PainKindPicker (large buttons a kind, joint pain's where, a name for Other) at the top of what scrolls, migraines and headaches copied to Health (permission asked once Undo's time runs out), with Undo for ten seconds after by Container.homeClock, through MigraineLogging, the words naming the kind, and under them, once an entry is logged and while it is offered for Undo or kept, TriggerPicker over a TriggerSelection the screen holds. When a read or a save fails with missingDataKey or wrongDataKey, a StartOverModel asks both stores whether they hold records under a missing key, and only if one does, runs one pass of key sharing (DataKeySharing.run()). If the stores still hold such records after it, StartOverPanel appears at the top of what scrolls: "Your earlier history can't be opened on this iPhone" (or iPad), a "Start a new history" button, then "Start over" or "Not now" to confirm, then the removal from the history and then the log, in a task of its own that leaving the screen doesn't stop, with its own words if it fails and Try again. A pass that fails offers nothing. (iOS)
Sources/HistoryFeature/          The history screen, HistoryView: Day, Week, Month and All buttons over two line charts (Swift Charts, through TimelineChart) of the weather's sea-level pressure and the barometer's (on a device with no barometer, BarometerService.isAvailable false, the readings synced from the iPhone, titled "Barometer, from your iPhone" on its line, in the readout and over its histogram, through the barometerIsOnThisDevice environment value; on one with a barometer, named by deviceName: "Your phone's barometer" on an iPhone, "Your iPad's barometer" on an iPad), then three of the weather's temperature (in the person's TemperatureUnit), relative humidity and the US AQI (its readout value with the EPA category: "42, Good"; "No air quality data for this period yet." when it has none), over the period, each marking every entry logged in it with a dashed RuleMark in its kind's color (PainMarkStyle: a DesignSystem chartMarker token and a Swift Charts symbol each, the kinds the person named sharing one), the symbol over each mark and a PainMarkLegend under the five lines only once an entry marked isn't a migraine (PainMarks), under a full-width button that hides or shows those marks ("Hide migraines", or "Hide marks" once the log holds another kind) and, under the period buttons, PainKindFilterPicker ("All kinds" and a button per kind logged, none with one kind), whose pick (kept across periods, and, with the buttons as last read, while a read of the log again fails) narrows the marks, the readout and the list to one kind, the words then naming that kind ("Headaches: —", "No headache started", "Headaches can't be shown right now.") or, under All kinds with another kind logged, pain in general ("Pain logged: —", "No pain started", "Your pain log can't be shown right now."), while over All the lines reach back to the earliest entry of any kind, so the span holds whatever is picked, scrubbed by a finger (chartXSelection, a RuleMark on both lines, sensoryFeedback on each new moment, a RuleMark on every line) or VoiceOver's adjustable action to a moment that a MomentReadout between the lines shows in large type (once the log holds another kind, each kind that started there on a line of its own after its PainMarkSymbol, read by VoiceOver as one sentence), kept once the finger lifts until Clear or another period, each line an Audio Graph too; the readout's "Add a migraine here" button, and a VoiceOver custom action on each line, open MigraineStartConfirmation, a panel under the readout (the start in large type, stepped a day, an hour or five minutes by large buttons within a BackdatedStart, the migraine logged within an hour named), which adds the migraine through MigraineLogging, marked and listed at once, with words and an UndoButton of its own under it for ten seconds by Container.historyClock (MigraineAddition holds that work); then, under one heading, a separate histogram of each source; then every entry logged under "Your log", newest first, each named by its kind, beside its symbol once the log holds another kind than migraine, what came before it once said ("Before it: poor sleep, stress"), a button that opens TriggerPicker in its row ("Add what came before it", "Edit what came before it", "Done" while open; TriggerEditor and TriggerEditing, one set of toggles on the screen at a time, which a migraine added at a moment also opens under its words), and a button that deletes it, from Health too; the readout and the words after a delete or an add name the kind ("Joint pain started at 3:42 PM", "2 migraines and 1 headache started") (iOS)
Sources/InsightsFeature/         The insights screen, InsightsView (in a regular width, below the accessibility text sizes, the PatternCards two to a row): the note that these are patterns, not causes, and not medical advice, then for each kind logged (a KindPicker, "All kinds" and a button a kind, once there are two) below 5 usable how many are logged, why some wait or can't be compared (the weeks after them, no weather at their hour or around it, others within a day: "28 of them came too close to another one to compare with ordinary days.", the weeks before logging began: "1 of them came too soon after you started logging to compare with the weeks before.") and the day patterns can start, how many more to log, or, while episodes too close together hold patterns back, what Headfront needs instead of a promise that logging more will start them, else "Checked N things; M stood out." and a PatternCard a pattern (one sentence that says the event came before the episodes, with its counts in the person's pressure and temperature units, and "How sure: …"), then under "Your latest migraines" ("Your latest migraine" over one) a PatternCard for each sign of the early look ("Before your migraine on Dec 18, the pressure fell 0.18 inHg or more over a day. That happens on about 1 in 8 of your ordinary days." for one episode, "Before 3 of your 3 latest migraines, …" or "Before 2 of your 3 latest migraines (Dec 15 and Dec 11), …" for several, "rarely" below 1 in 50, "How sure: too early to tell; 1 migraine is not a pattern." or "3 migraines are not a pattern yet.") or one sentence when nothing rare came before them, then, first, the summary of what the latest episodes shared in the SummaryWriter's words ("Around both your migraines, the pressure was falling and kept falling for about 15 hours, to the lowest of the week (about 29.65 inHg). The temperature dropped about 20 °F and the humidity rose about 30 points, all within the same 6 hours; nights often cool and turn damp like this too. On Dec 17 the temperature and the humidity did the same, but the pressure stopped falling near 29.95 inHg, and no migraine came."; when they shared nothing, "… didn't change much." only for a part every card shows steady, and for the pressure no card's low a hectopascal or more below; "the temperature rose about 9 °F" for a part that went the other way around most of them; "The pressure differed from one migraine to the next." otherwise), or "Checked 26 things; none were unusual for you before these migraines." when no card holds a change and no sign came (with nothing checked, "Headfront needs a few more days of logging to compare this migraine with your ordinary days."), one line under it ("Each change is the biggest up to 8 hours after the logged time; the low looks a day ahead."), then an EpisodeCard for each of up to five short lines ("Dec 19, logged 10:10 PM"; "Pressure 29.93 inHg, falling"; "Around it: pressure −0.16 inHg (12 h) · temperature −20 °F (6 h) · humidity +30 pts (6 h)", the summary's window, so its figures match the summary's; "Next day: low 29.66 inHg 15 h later, the week's lowest"; the rarest change's line when one is rare: "Only about 1 in 20 of your ordinary nights saw the temperature drop this far."), each line spelled out for VoiceOver, then under "Also before them" every early sign (each spans a day or 3 hours at a fixed threshold, which the summary never states), then "What you noted", the trigger counts; days in the insights calendar (InsightUnits); the log, a year and four weeks of history and the calendar's load read together in .task (async let; a calendar failure leaves it out, any other failure fails the screen) and analysed off the main actor, the analysis stopping between kinds once the screen goes away; all copy in InsightsCopy.swift, InsightsCopy+WeatherAround.swift and InsightsCopy+EpisodeCard.swift, the same type (iOS)
Sources/SummaryWriting/          The Insights summary's words: SummaryDraft (the facts as numbers and dates, the template's sentences, and accepts(_:), which refuses words that are blank, change the order of the template's numbers or what each counts (a number taken with the month before it or the word or unit after it), add or drop a month name or unit symbol, or name a cause, a trigger or an aura the template doesn't); a @Mockable SummaryWriter (Container.summaryWriter) whose _SummaryWriter rewrites the template through a @Mockable SummaryLanguageModel seam (Container.summaryLanguageModel; FoundationModels' on-device SystemLanguageModel, guided generation, greedy, instructions to add nothing and keep the order) where it is available, and returns the template otherwise, on any error or cancellation, or when accepts(_:) refuses the words
Sources/SettingsFeature/         The settings screen, SettingsView (one column held to the readable width on an iPad): the unit every pressure shows in, the unit every temperature shows in (each pick tracked as PressureUnitPicked or TemperatureUnitPicked), "Your main kind of pain" (a row a kind, Other asking for a name), CalendarSection ("Use your calendar", which asks through CalendarService and then shows the answer; its step held in SettingsView so ViewInspector reads it), HealthSection ("Use your Health data for predictions", which asks through HealthService, then says Headfront uses what the person shares and that Health decides which kinds, as HealthKit never says; its step held in SettingsView too), MatchNotificationSection ("Tell me when the forecast looks like my migraine days", naming the main kind, a switch row off until turned on through MatchNotificationPreference, which then asks to allow notifications, with where it stands in words under it, and where to allow them when refused; its step held in SettingsView too), SyncSection ("Sync with your other devices", a full-width row with the toggle trait, on until turned off, with DeviceSync's status in words under it, "Checking…" while a pass or a change runs, which it starts when no pass has ended this launch, each flip tracked as SyncSwitched; its step held in SettingsView too), AnalyticsSection ("Help improve Headfront": what is noted and what never is, and "Share how you use Headfront", a switch row off until turned on, through AnalyticsClient; its state held in SettingsView, read again after the onboarding shown from here), buttons that show the onboarding again and its sources in the screen's place, and last DataSourcesSection, the CC BY 4.0 credit for Open-Meteo's weather and the CAMS air quality data, each with its link (iOS)
Sources/OnboardingFeature/       OnboardingView (each page and SourcesView held to the readable width on an iPad): pages on weather and falling pressure as triggers (every figure citing a study in Citation.all), what Headfront does, then motion and location access, each asked for or showing the earlier answer (on a device with no barometer, BarometerService.isAvailable false, no motion page and no motion prompt, and the location page says the pressure comes from the weather where the person is and the readings synced from their iPhone), the words naming the device by deviceName ("Shows the iPad's question…"), and last AnalyticsPageView, whether the person will share how they use the app ("Share how I use Headfront" and "Not now" alike, or that it is on and Done), Skip on every page, finishing or skipping kept in the OnboardingRecord and tracked as OnboardingEnded; SourcesView, each study with its DOI link; all copy in OnboardingCopy.swift (iOS)
Sources/RootFeature/             RootView, the app's first view: the onboarding until finished or skipped, then Home, History, Insights and Settings under a bar of four buttons, each name kept on one line, along the bottom on an iPad too, each screen and the onboarding tracked as viewed (trackScreen, by ScreenName), and the device's deviceName set for every screen under it (iOS)
Apps/MigraineTracker/                The iOS app, for iPhone and iPad (families; on the iPad every orientation, so Split View and Slide Over): the composition root (which holds the data key's creation gate and runs key sharing at launch, from init, so a process the system wakes in the background for the watch runs a pass too; each time the app comes to the front, beside the fill, which waits for it only while the device holds no key; and before each background fill while the device holds none; then, at launch and each time it comes to the front, a pass of CloudSync's DeviceSync through DeviceSyncTrigger, after key sharing, its state in Application Support's DeviceSync.state; usage analytics' SegmentStore registered, its tracker bootstrapped and set at the root, and in debug builds DebugDrawerDestination and the drawer's Analytics plugin; no remote destination), Info.plist (background fetch and remote notifications), the HealthKit, CloudKit and development push (aps-environment) entitlements (Simulator.entitlements on simulator builds: the same plus a SIMULATOR. application identifier and Keychain group, so the data protection Keychain lets it in), the ios_application, and the debug drawer's trigger
Apps/MigraineTrackerSmokeTests/      The one XCUITest, against the built app, on an iPhone and on an iPad (MigraineTrackerSmokeTestsIPad, tools/ui_test:ipad_runner) (`just smoke`)
Apps/MigraineTrackerWatch/           The Apple Watch app the iOS app embeds: its composition root (the watch's migraine log on disk, the report's Keychain store, MigraineSender, PressureReportReceiver and PressureReportKeeper run at launch) and WatchHomeView as its screen; Apps/MigraineTrackerWatchLaunchTests its launch check
Apps/MigraineTrackerWatchWidget/     The watch app's WidgetKit extension (watchos_extension, an app extension): its composition root registers the report's Keychain store and shows PressureWidget. Both targets name the shared Keychain group in their entitlements: `SIMULATOR.` in Simulator.entitlements, `$(AppIdentifierPrefix)` in Device.entitlements, which the team's wildcard profile covers
tools/snapshots/                 assertBazelSnapshot: snapshot references read from the test bundle under Bazel
tools/test_host/                 The empty app every simulator test runs inside, so windows get a scene, and their runner
tools/ui_test/                   The runner every UI test (`ios_ui_test`) takes, or its pre-action for one's own: it uninstalls the app first
tools/watchos/                   The watchOS simulator tests' runner (WATCH_SIMULATOR_TESTS) and the hosted ones' app
tools/apple_simulator/           The runner rule those take, the host apps' code, and the rule that builds the tests for devices
tools/iphone/                    The scripts `just phone-install` and `just phone-provision` run, and their test
tools/app_icon/                  The script `just app-icon` runs to draw the app icon into Apps/MigraineTracker's AppIcon.icon
tools/lint.bzl                   `just lint`: SwiftLint (.swiftlint.yml) and a11y-check over first-party targets
Tests/MigraineTrackerTestSupport/    Shared test fixtures (data only)
scripts/modules.py               The module graph
scripts/mutants/<Module>.py      Planted bugs for `just mutate <Module>` (scripts/mutate.py)
tools/                           Bazel rule wrappers (warnings as errors, Swift 6 mode), DocC rules;
                                 tools/bazel (BuildBuddy, sweeping stale output bases)
docs/agents/                     How-tos for one kind of change each, linked from below
```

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
| `just test-release` | `--config=release`: builds and runs only the `XPerformanceTests` targets |
| `just modules` | Regenerate build files from `scripts/modules.py` |
| `just sources` | Rewrite the checked-in copies of generated sources (`GENERATED_SOURCES`), which each `<Name>_test` checks |
| `just resolve` | Re-resolve the external packages (`swift/Package.resolved`) after editing `PACKAGES` |
| `just docs` | Combined DocC site into `.build/docs` |
| `just generate` | Xcode project from the Bazel graph, in `xcode/` |
| `just buildbuddy-key` | Store the BuildBuddy key in the Keychain (once per Mac; builds then use the remote cache) |
| `just template-update` | Merge the project template's changes since `.template.json`'s commit; resolve conflicts, then `just modules`, `just test` |
| `just run` | The app in the simulator (`bazel run //Apps/MigraineTracker`; .bazelrc names the device) |
| `just lint` | SwiftLint and a11y-check over every first-party target; `just test` runs it first |
| `just smoke` | The XCUITest smoke test, launching the built app in the iPhone and iPad simulators |
| `just run-watch`, `just watch-smoke` | The Apple Watch app in the watch simulator, without the iPhone app; its launch check, a test hosted in it |
| `just phone-provision [udid]` | Once per new iPhone: Xcode's automatic signing registers it and makes the app's provisioning profile |
| `just phone-install [udid]`, `just phone-install-release [udid]` | Install and launch a debug (or optimized) build on the connected iPhone, waiting up to `PHONE_UNLOCK_WAIT` seconds for it to be unlocked |
| `just record-snapshots` | Re-record every snapshot reference after a change to how a screen looks |
| `bazel query 'rdeps(//Tests/..., //Sources/X)'` | Test targets affected by a change to X |

- Debug is the default configuration. Every test target except the `XPerformanceTests` ones is
  tagged `debug-only`, which `--config=release` filters out.
- A test that bounds wall-clock time, or runs a large input under `.timeLimit`, belongs in
  `Tests/X/Performance/`.
- Release builds use their own output base (see the justfile). Don't create other output bases
  or copies of the repo, and shut down any extra Bazel server you start.
- `tools/load-gate` (a Claude Code hook) holds a command that builds or tests while the machine
  is busy, and says how long it waited. `LOAD_GATE=off` turns it off; its docstring has the rest.
- Run suites through Bazel. There is no SwiftPM package to `swift test`.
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
  Control-D or a shake, in debug builds only. Debug-only tools are plugins installed from the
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
  rather than depending on a label to get there.
- **A view is a function of its state.** The state is one enum (`ViewState`) with a case per
  screen the view can show, set in one place from what the service returned. The view resolves its
  service and clock with `@ConstructorInjected`. Work starts in `.task` (`.task(id:)` restarts it
  when its input changes) and checks `Task.isCancelled` before writing state.
- **View tests** use ViewInspector: host the view (`ViewHosting.host`), act through
  `sut.inspection.inspect` (`setInput`, `tap`), advance the `TestClock`, then inspect what it shows.
  They run `@MainActor`, `.serialized`, under `withMainSerialExecutor`, each with its own
  `withTestContainer`. The main actor rules out a test's own serial executor (Tests), and
  `withMainSerialExecutor`'s process-wide hook is safe here because Bazel runs each test target
  in a process of its own, and each simulator target one suite at a time (`SERIAL_SUITES_ENV` in
  `scripts/modules.py`; Swift Testing would otherwise run its suites side by side). The view's `let inspection = Inspection<Self>()` and its `.onReceive` are the
  one hook production code carries for tests.
- **Snapshot tests** pin how each state renders: light and dark, and Dynamic Type at `.xSmall` and
  `.accessibility5`, through `assertBazelSnapshot`. Each screen also has an `<Screen>IPadSnapshotTests`
  suite at `.iPadPro11(.landscape)` with `horizontalSizeClass = .regular`, pinning its regular-width
  layout. Each sets every trait it renders by, the color
  scheme included, or the image takes the simulator's own setting. A snapshot is worth only what a
  person reads in it, so look at every recorded image before committing it. After a change to how a
  screen looks, `just record-snapshots`, then review the changed images in `git diff`.
- **The smoke test** (`Apps/MigraineTrackerSmokeTests`) is the one XCUITest, and the one use of
  XCTest: launch the app, do the main thing, see the result. Everything else is proved by view and
  snapshot tests, which are fast and deterministic. `just smoke` after a change to the app target or
  to how screens connect. Its runner, `//tools/ui_test:runner`, uninstalls the app first, since an
  install over an earlier one can keep the old binary; any other `ios_ui_test` takes it too, and a
  runner of the project's own takes `pre_action = "//tools/ui_test:uninstall_apps"`.
- **The Apple Watch app** (`Apps/MigraineTrackerWatch`) is a single-target watchOS app that the iPhone
  app embeds (its `watch_application`). It uses the iPhone app's services, but its screen is its
  own: `IOS_MODULES` build for iOS alone, so the screen lives in `WatchHomeFeature`, a module
  outside `IOS_MODULES` and the umbrella, whose tests run hosted in the watch simulator
  (`HOSTED_SIMULATOR_TESTS`). swift-snapshot-testing has no image strategy on watchOS, so the
  watch screen has view tests and no snapshots. Its
  bundle ID is the iPhone app's with `.watchkitapp` after it, and its Info.plist names the iPhone
  app's in `WKCompanionAppBundleIdentifier`: change all three together. It builds at
  `WATCHOS_MINIMUM` (`just modules` checks). A service it uses lists its test target in
  `WATCH_SIMULATOR_TESTS`, so its tests run in the watch simulator and build for watch devices.
  `just watch-smoke` runs a test inside the launched app, which proves it installs and starts.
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
- **Accessibility**: every control has an `accessibilityLabel`; an image that only decorates is
  `accessibilityHidden(true)`; rows that read as one item combine (`.accessibilityElement(children:
  .combine)`); animations respect `accessibilityReduceMotion`; sizes that should grow with text use
  `@ScaledMetric`. `just lint` runs a11y-check over the views.
- **Design tokens**: colors and fonts come from `DesignSystem` (`Color.textPrimary`,
  `Font.titleBold`), each with light and dark values and a Dynamic Type text style, never a literal
  in a view.
- `just lint` (SwiftLint, `--strict`, `.swiftlint.yml` plus `.swiftlint-tests.yml` for tests) must
  pass; fix the code rather than disable a rule inline.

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

1. **Code and docs.** The implementation, with doc comments per "Docs" below. A new module gets a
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
There is no CI, so nothing checks a push but you: verify the committed state in a clean worktree
first, `bazel test //...` in debug, then `--config=release`.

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
- Public types are value types. Mutation returns a new value or is a clearly named `mutating`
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
  don't pin logs.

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
