# Planted bugs for HistoryBackfill; run with `just mutate HistoryBackfill`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/HistoryBackfill/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): airqualitycancellationswallowed. A
# cancellation the air quality's fetch swallows is still found by the check before the fill stores,
# so the fill throws CancellationError and keeps nothing either way; the catch is there so a
# cancellation isn't logged as a failure.
#
# Not planted: the air quality fetch's `return answered` after a failure turned into `continue`.
# Its requests never span more than the 90 days, which one request covers (AirQualityGaps), so
# there is never a second request to skip, and no test can tell them apart.
#
# Not planted: asking the two sources one after the other. Every spelling of it (`let` with
# `try await` for an `async let`) leaves an `await` the compiler warns has nothing to wait for, and
# warnings are errors, so it can't be built into the schemata; the test that each source waits for
# the other to be asked pins it.
#
# Not planted: AirQualityGaps.addingAirQuality's `added[hour] == nil`. Without it a second weather
# reading with conditions in the hour replaces the first as the one copied, and the hour still gets
# one reading carrying its air.
#
# Not planted: fillWhileActive's `while !Task.isCancelled` and its `catch where Task.isCancelled`
# return. Each is a shortcut: without it a cancelled loop still ends, at the clock's sleep, which
# throws once the task is cancelled, so no test can tell them apart. Its opposite, a loop that
# returns on any error, is planted (failureends).
#
# Not planted: the fill's `try Task.checkCancellation()` before it stores. The weather source's last
# answer is executed just before, and Afluent's own check after every execution throws first when
# the fill was cancelled, so no test can reach it.
#
# Not planted: the BGTaskScheduler adapter's registration and its task wrapper (the iOS branch of
# _BackgroundTaskScheduler.swift). Registering an identifier the test host doesn't permit stops the
# process, and only the system hands out a BGTask. Its submit, which the simulator refuses, is
# planted.
#
# Not planted: the background refresh's check before the work after its fill. It is a shortcut:
# without it the work's `execute()` still runs in the cancelled task, and Afluent cancels a unit of
# work executed there before it starts, so the work doesn't run either way (the expiry test pins
# that it doesn't).
#
# Not planted: the work after a background fill run in a task of its own rather than awaited. The
# test that the system is told only once the work is done checks it while the work is held, and the
# unawaited form would tell the system at a moment no gate can pin, so a mutant would survive by
# timing alone. Skipping the work, which that test catches, is planted (afterfillskipped).
#
# Not planted: the shared fill leaving the cache when it ends, fails or is cancelled, before it
# starts too. Afluent's shareFromCache does that (1.1.70, AFLU-105), not this module; the tests that a
# fill executed by a task already cancelled leaves the next to run, and that a fill executed after
# its run ended leaves the newer run in flight, pin it here.
#
# HistoryBackfill.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["HistoryBackfillTests"]

F = "WeatherFill.swift"
G = "AirQualityGaps.swift"
W = "WeatherFillSchedule.swift"
B = "_BackgroundTaskScheduler.swift"
R = "StoredWeatherReadings.swift"

MUTANTS = [
    Mutant("nolocationasfilled", F, "WeatherFillResult.noLocation", "WeatherFillResult.filled(hours: 0)"),
    Mutant("coordinateswapped", F, "coordinate.latitude", "coordinate.longitude"),
    Mutant("gapsunfiltered", F, "gaps.contains($0.timestamp)", "true"),
    Mutant("emptyappended", F, "!readings.isEmpty", "true"),
    Mutant(
        "savecancellable", F,
        "try await Task { try await historyStore.append(readings).execute() }.value",
        "try await historyStore.append(readings).execute()",
        mode="stmt",
    ),
    # The mutant before this one writes a second append, before the one in a task of its own.
    Mutant("notappended", F, "try await historyStore.append(readings).execute()", "", mode="stmt", nth=1),
    Mutant("feednotsent", F, "storedReadings.send(readings)", "", mode="stmt"),
    Mutant("countsweather", F, "readings.count", "weather.count"),
    Mutant("notshared", F, "work(until: now).shareFromCache(inFlight, strategy: .cacheUntilCompletionOrCancellation)", "work(until: now)"),
    Mutant("restartsshared", F, ".cacheUntilCompletionOrCancellation", ".cancelAndRestart"),
    Mutant("recentspanlong", F, "2 * 24 * 3_600", "3 * 24 * 3_600"),
    Mutant("firstspanshort", F, "90 * 24 * 3_600", "89 * 24 * 3_600"),
    Mutant("recentwindowskipped", F, "recentWeather.isEmpty", "true"),
    Mutant("newestignored", F, "newest ?? earlier.start", "earlier.start"),
    Mutant("newestnotheld", F, "newest.map { [$0] } ?? []", "[]"),
    # `$0.source == .weather` in order: the weather readings' filter, then holdsWeatherWithoutConditionsAlone's.
    Mutant("barometercounted", F, "$0.source == .weather", "true", nth=0),
    Mutant("pressureonlyreadsearlier", F, "!recentReadings.holdsWeatherWithoutConditionsAlone", "true"),
    Mutant("pressureonlyfillsrecent", F, "interval = DateInterval(start: earlier.start, end: now)", "interval = recent", mode="stmt"),
    Mutant("barometerholdsweather", F, "contains { $0.source == .weather }", "!isEmpty"),
    Mutant("pressureonlycounted", F, "$0.conditions != nil", "true"),
    Mutant("afterfillskipped", W, "await Self.run(afterFill, .afterFill)", "", mode="stmt"),
    Mutant("beforefillskipped", W, "await Self.run(beforeFill, .beforeFill)", "", mode="stmt"),
    Mutant("activeintervalshort", W, "Duration.seconds(15 * 60)", "Duration.seconds(14 * 60)"),
    Mutant("nolocationintervallong", W, "Duration.seconds(60)", "Duration.seconds(120)"),
    Mutant("backgroundintervalshort", W, "Duration.seconds(60 * 60)", "Duration.seconds(30 * 60)"),
    Mutant("nolocationwaitslong", W, "Self.noLocationInterval", "Self.activeInterval"),
    # `Self.activeInterval` in order: the filled case's, the one the mutant before this one wrote
    # into the no-location case, then the failure's.
    Mutant("filledwaitsaminute", W, "Self.activeInterval", "Self.noLocationInterval", nth=0),
    # The mutant before this one wraps the filled case's in another `Self.activeInterval`.
    Mutant("failurewaitsaminute", W, "Self.activeInterval", "Self.noLocationInterval", nth=2),
    # `Task.isCancelled` in order: the background refresh's check before its fill, its check before
    # the work after its fill, its check before compacting, its check when it tells the system how
    # it went, the loop's condition, the catch's, then the check after compacting. The second isn't
    # planted (see above).
    Mutant("expiredrefreshfills", W, "Task.isCancelled", "false", nth=0),
    Mutant("failureends", W, "Task.isCancelled", "true", nth=5),
    Mutant("expiredrefreshcompacts", W, "Task.isCancelled", "false", nth=2),
    Mutant("expiredcompactionsucceeds", W, "Task.isCancelled", "false", nth=3),
    # Compacting the history: `await Self.compact(historyStore)` in order: the background
    # refresh's, then the open app's. Not planted: the guard after the open app's compaction, as a
    # cancelled task's sleep ends the loop the same way.
    Mutant("refreshnotcompacting", W, "await Self.compact(historyStore)", "", mode="stmt", nth=0),
    Mutant("activenotcompacting", W, "await Self.compact(historyStore)", "", mode="stmt", nth=1),
    Mutant("compactseachfill", W, "compacted = true", "", mode="stmt"),
    Mutant("completedalwayssucceeds", W, "result != nil", "true"),
    Mutant("expirationignored", W, "task.setExpirationHandler { fill.cancel() }", "", mode="stmt"),
    # `Self.submit(identifier, to: scheduler)` in order: the handler's, the registration's, then
    # scheduleBackgroundFill's.
    Mutant("handlernotresubmitting", W, "Self.submit(identifier, to: scheduler)", "", mode="stmt", nth=0),
    Mutant("registrationnotsubmitting", W, "Self.submit(identifier, to: scheduler)", "", mode="stmt", nth=1),
    Mutant("schedulenotsubmitting", W, "Self.submit(identifier, to: scheduler)", "", mode="stmt", nth=2),
    # `registered` in order: its declaration, the guard, then the log message.
    Mutant("refusalignored", W, "registered", "true", nth=1),
    # `backgroundInterval` in order: its declaration, then the submit's.
    Mutant("submitdelaywrong", W, "backgroundInterval", "activeInterval", nth=1),
    # `throw .notScheduled` in order: the iOS adapter's, then the stand-in's.
    Mutant("refusedsubmitsilent", B, "throw .notScheduled", "", mode="stmt", nth=0),
    Mutant("standinsubmitsilent", B, "throw .notScheduled", "", mode="stmt", nth=1),
    Mutant("standinregisters", B, "false", "true"),
    # `Date()` in order: the background refresh's fill, the open app's fill, then the compaction's.
    Mutant("refreshfillsforever", W, "Date()", "Date.distantFuture", nth=0),
    Mutant("activefillsforever", W, "Date()", "Date.distantFuture", nth=1),
    Mutant("compactsforever", W, "Date()", "Date.distantFuture", nth=2),
    Mutant("emptysent", R, "!readings.isEmpty", "true"),
    Mutant("notsent", R, "subject.send(readings)", "", mode="stmt"),
    Mutant("airqualitynotattached", F, "$0.carrying(answered[$0.timestamp.gmtHour])", "$0"),
    Mutant("airadditionsdropped", F, "(window.weather + unreadWeather).addingAirQuality(from: answered)", "[PressureReading]()"),
    Mutant("unreadnotadded", F, "window.weather + unreadWeather", "window.weather"),
    # `return answered` in order: the failure's, then the end's.
    Mutant("airqualityfailurefailsfill", F, "return answered", "throw error", mode="stmt", nth=0),
    Mutant("airqualitycancellationswallowed", F, "throw CancellationError()", "return answered", mode="stmt"),
    Mutant("omittedhourleftwithout", F, "byHour[hour] ?? AirQuality()", "byHour[hour]"),
    Mutant("unreadnever", F, "recentWeather.contains { $0.airQuality != nil } ? nil : earlier", "nil"),
    Mutant("unreadalways", F, "recentWeather.contains { $0.airQuality != nil } ? nil : earlier", "earlier"),
    Mutant("unreadreadunanswered", F, "unread.hoursStartingWithin.contains(where: { answered[$0] != nil })", "true"),
    Mutant("weathergapsnotaskedforair", G, "weatherGaps.contains(start)", "false"),
    # `lacking.contains(hour)` in order: the gaps', then the additions'.
    Mutant("lackingnotaskedforair", G, "lacking.contains(hour)", "false", nth=0),
    Mutant("unreadnotaskedforair", G, "unread?.holdsHour(starting: start) == true", "false"),
    Mutant("airwindowtwodays", G, "now.addingTimeInterval(-_WeatherFill.firstSpan)", "now.addingTimeInterval(-_WeatherFill.recentSpan)"),
    Mutant("airqualityheldignored", G, "Set(withConditions.filter { $0.airQuality != nil }.map(\\.timestamp.gmtHour))", "Set<Int>()"),
    # The mutant before last keeps the gaps' `lacking.contains(hour)` once, ahead of the additions'.
    Mutant("airqualityaddedtoheld", G, "lacking.contains(hour)", "true", nth=1),
    # The ground's height carried to the reading with its air quality.
    Mutant("elevationnotcarried", G, "elevation", "nil", nth=1),
    # Readings retrieved before their hour ended (MT-68).
    Mutant("retrievalnotstamped", F, "reading.retrieved(at: now)", "reading"),
    Mutant("retrievalnotcarried", G, "self.retrievedAt", "nil"),
    # `retrievalTime` is named in the doc comment, then as the parameter, then as the reading's time
    # of retrieval.
    Mutant("retrievaldatewrong", G, "retrievalTime", "nil", nth=2),
    Mutant("estimateholdsforever", F, "!$0.isProvisional || $0.endOfHour > now", "true"),
    Mutant("estimateneverholds", F, "!$0.isProvisional || $0.endOfHour > now", "!$0.isProvisional"),
    Mutant("estimateholdsatitsend", F, "$0.endOfHour > now", "$0.endOfHour >= now"),
    Mutant("supersedednotremoved", F, "removingSuperseded()", "self"),
    Mutant("recentestimateholds", F, "recentReadings.weatherWithConditions.holdingTheirHour(at: now)", "recentReadings.weatherWithConditions"),
    Mutant("earlierestimateholds", F, "historyStore.readings(in: earlier).execute().weatherWithConditions.holdingTheirHour(at: now)",
           "historyStore.readings(in: earlier).execute().weatherWithConditions"),
    Mutant("unreadestimateholds", F, "historyStore.readings(in: unread).execute().weatherWithConditions.holdingTheirHour(at: now)",
           "historyStore.readings(in: unread).execute().weatherWithConditions"),
    Mutant("endedestimaterefills", F, "weatherWithConditions.isEmpty", "true"),
]
