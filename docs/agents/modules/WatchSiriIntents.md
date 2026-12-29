# Sources/WatchSiriIntents

- The watch app's App Intents and App Shortcuts (outside the umbrella), apart from SiriIntents because rules_apple reads one module alone for each app and the iPhone's stands on services the watch doesn't have;
- each a thin AppIntent over a struct tested without Siri, none opening the app: LogPainIntent (a FixedPainKind of its own, or else the main kind of the PressureReportStore's report, a migraine before one arrives; starting now; mainKindUnknown rather than a migraine when no kind was said and the report can't be read) over PainLogger: a probable repeat, in RecentEntries (WatchTransfer) or the watch's log (RepeatLookup, 3 seconds at most), asked about in the screen's words ("You logged a headache at 3:44 PM. Log another?"), the look and the save one job on Container.siriLogQueue (.cached) and the question outside it, saved through MigraineSender.keep(_:), which sends it at once, then put in RecentEntries, notSaved when the log can't be read or written, and what was logged, when, and that History on the iPhone deletes it said only once it is;
- RiskIntent over RiskAnswer (the report's risk of the main kind for the next 24 hours, or that there is none yet);
- PressureIntent over PressureAnswer (the report's pressure in its unit, its trend and its 3-hour change, SpokenPressure);
- each giving the weather's age past 3 hours (WeatherAge), and saying so when no report has come or it can't be read, as before the watch is first unlocked.
- Logging and the risk are requiresAuthentication, the pressure alwaysAllowed.
- Every intent waits at IntentGate (IntentSupport).
- HeadfrontShortcuts holds the iPhone's phrases for these three;
- Siri on the watch takes those words alone, as the build makes the model for words near them for iOS only.
- Its log line goes to the category "OnDevice" alone, and nothing is tracked.
- Apps/MigraineTrackerWatch's app_intents_test pins the intents, policies and phrases in the built app
