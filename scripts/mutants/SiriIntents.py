# Planted bugs for SiriIntents; run with `just mutate SiriIntents`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/SiriIntents/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression. Every
# mutant must be caught; one that survives needs a test, or a note here saying why it is equivalent to
# the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the log lines; the
# lengths of the limits (RiskAnswer.limit, PainLogger.lookupLimit, CurrentHourWeather.fillLimit and
# PressureAnswer.forecastLimit), as the tests end every wait at once rather than time it; the intents' titles, phrases and policies, which the compiler wants as literals
# and Apps/MigraineTracker's app_intents_test pins in the built app; and the question about a repeat
# as an intent asks it, which only the system can answer (PainLoggerTests ask it by a closure).
#
# SiriIntents.pins.json beside this file names the tests that caught each mutant; `just mutate` writes
# it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a mutant before
# it counts as caught (120 by default).

TESTS = ["SiriIntentsTests"]

L = "PainLogger.swift"
F = "NamedPainFinder.swift"
R = "RiskAnswer.swift"
A = "PressureAnswer.swift"
W = "PressureWords.swift"
G = "IntentGate.swift"
I = "LogPainIntent.swift"
E = "LogEarlierPainIntent.swift"
N = "NamedPain.swift"
D = "DeviceLock.swift"
T = "SpokenTime.swift"
C = "CurrentHourWeather.swift"
LW = "LimitedWait.swift"

MUTANTS = [
    # Logging: what is saved, what is refused, and what is said.
    Mutant("startignored", L, "start ?? now", "now"),
    Mutant("kindignored", L, "kind ?? mainKind.kind", "mainKind.kind"),
    Mutant("futureaccepted", L, "entry.start <= now", "true"),
    Mutant("nowrefused", L, "entry.start <= now", "entry.start < now"),
    Mutant("repeatunasked", L, "try await confirm()", None, mode="stmt"),
    Mutant("cancelledsaves", L, "!cancelled.isCompleted", "true"),
    Mutant("notcopiedtohealth", L, "saved?.abandon(health: health, unkept: unkept, queue: healthQueue)", None, mode="stmt"),
    # An entry saved, whose answer a cancellation loses. Before the mutants of the same sentence.
    Mutant("cancellationlosestheanswer", L,
           '        return "Logged \\(namesKind ? entry.kind.nounPhrase : "your pain") \\(when). You can delete it in Headfront\'s History."',
           '        try Task.checkCancellation()\n        return "Logged \\(entry.kind.nounPhrase) \\(when)."', mode="stmt"),
    # What a locked device gives away: the question, the main kind, and the lock itself misread. The last
    # is caught by the simulator's DeviceLockTests, as a Mac has no lock to tell.
    Mutant("askedwhilelocked", L, "!lock.isLocked()", "true", nth=0),
    Mutant("neverasked", L, "!lock.isLocked()", "false", nth=0),
    Mutant("kindnamedwhilelocked", L, "!lock.isLocked()", "true", nth=1),
    Mutant("saidkindunnamed", L, "namesKind ? entry.kind.nounPhrase : \"your pain\"", '"your pain"'),
    Mutant("lockinverted", D, "!UIApplication.shared.isProtectedDataAvailable", "UIApplication.shared.isProtectedDataAvailable"),
    # Two requests at once, each on a queue of its own; the confirmed entry dated by the clock of its save
    # rather than of the request.
    Mutant("queuenotshared", L, "Factory(scope: .cached) { SerialTaskQueue() }", "Factory { SerialTaskQueue() }"),
    Mutant("startmoves", L, "save(entry, unlessRepeated: false)",
           "save(MigraineEntry(start: start ?? wallClock.now, kind: entry.kind), unlessRepeated: false)"),
    # The time a past moment is told by.
    Mutant("todayneverso", T, "calendar.isDate(date, inSameDayAs: now)", "false"),
    Mutant("yesterdayneverso", T, "calendar.isDate(date, inSameDayAs: yesterday)", "false"),
    Mutant("yearalwayssaid", T, "isThisYear ? day : day.year()", "day.year()"),
    Mutant("yearneversaid", T, "isThisYear ? day : day.year()", "day"),
    # The names offered.
    Mutant("everynamelost", F, "PainKind.Category.present(in: entries)", "PainKind.Category.present(in: [MigraineEntry]())"),
    Mutant("unreadablelogoffersnone", F, "throw error", "return []", mode="stmt"),
    # The risk: filled first, the last one worked out when time runs out, and its words.
    Mutant("riskalwaysfills", R, "!Self.holdsCurrentHour(history, now: now)", "true"),
    Mutant("riskneverfills", R, "!Self.holdsCurrentHour(history, now: now)", "false"),
    Mutant("unreadablefills", R, "            return true", "            return false", mode="stmt"),
    Mutant("lastriskneverused", R, "riskService.lastRisk(of: kind)", "Optional<WorkedOutRisk>.none"),
    Mutant("lastriskofanyage", R, "0 ... Self.oldestAge ~= now.timeIntervalSince(last.workedOutAt)", "true"),
    Mutant("ageneversaid", R, "last.workedOutAt < CurrentHourWeather.hour(of: now)", "false"),
    Mutant("agealwayssaid", R, "last.workedOutAt < CurrentHourWeather.hour(of: now)", "true"),
    Mutant("zerominutes", R, "max(60, now.timeIntervalSince(last.workedOutAt))", "now.timeIntervalSince(last.workedOutAt)"),
    Mutant("ageroundedup", R, ".hide(rounded: .down)", ".hide(rounded: .up)"),
    Mutant("levelsentencealways", R, "label.level != nil", "true"),
    Mutant("levelsentencenever", R, "label.level != nil", "false"),
    Mutant("reasondropped", R, "[opening] + label.summary", "[opening]"),
    # The pressure: what is read, and when.
    Mutant("alwaysfills", A, "!CurrentHourWeather.isHeld(in: readings, now: now)", "true"),
    Mutant("neverfills", A, "!CurrentHourWeather.isHeld(in: readings, now: now)", "false"),
    Mutant("barometerholdsthehour", C, "$0.source == .weather && $0.timestamp >= hour(of: now)", "$0.timestamp >= hour(of: now)"),
    Mutant("anyhourholds", C, "$0.source == .weather && $0.timestamp >= hour(of: now)", "$0.source == .weather"),
    Mutant("notreadagain", A, "readings = try await self.readings(until: now)", None, mode="stmt"),
    Mutant("anyagetold", A, "$0.timestamp >= now.addingTimeInterval(-oldestAge)", "true"),
    Mutant("oldesttold", A, "$0.timestamp < $1.timestamp", "$0.timestamp > $1.timestamp"),
    Mutant("forecastforold", A, "words.isOld(latest, now: now)", "false"),
    # The pressure's words.
    Mutant("staleatthree", W, "now.timeIntervalSince(reading.timestamp) > Self.staleAge", "now.timeIntervalSince(reading.timestamp) >= Self.staleAge"),
    Mutant("directionflipped", W, 'rounded < 0 ? "down" : "up"', 'rounded < 0 ? "up" : "down"'),
    Mutant("nochangenever", W, "rounded == 0", "false"),
    Mutant("sizesigned", W, "abs(rounded.value)", "rounded.value"),
    Mutant("alwaystoday", W, "calendar.isDate(time, inSameDayAs: now)", "true"),
    Mutant("alwaystomorrow", W, "calendar.isDate(time, inSameDayAs: now)", "false"),
    Mutant("agenevergiven", W, 'isOld ? "The newest weather is \\(age(of: latest, now: now)) old." : nil', "nil"),
    Mutant("waswhilenew", W, 'isOld ? "was" : "is"', '"was"'),
    Mutant("locationunsaid", W,
           'needsLocation ? "It doesn\'t know where you are yet, so it can\'t get the weather." : "Open it while you\'re online to get one."',
           '"Open it while you\'re online to get one."'),
    Mutant("locationunsaidwithabarometer", W, 'needsLocation ? "Headfront doesn\'t know where you are yet, so it can\'t get the weather." : nil', "nil"),
    # A limit that cancels the work it stops waiting for.
    Mutant("limitcancelsthework", LW, "ended.timeout(limit, clock: clock).execute()", "timeout(limit, clock: clock).execute()"),
    # The gate, each intent and the query that wait at it, and what the intent hands on.
    Mutant("logpaindoesnotwait", I, "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("logearlierpaindoesnotwait", E, "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("riskdoesnotwait", "RiskIntent.swift", "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("pressuredoesnotwait", "PressureIntent.swift", "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("namedpaindoesnotwait", N, "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("gateneveropens", G, "isOpen.send(true)", None, mode="stmt"),
    Mutant("fixedovernamed", I, "named?.kind ?? kind?.kind", "kind?.kind ?? named?.kind"),
]
