# Planted bugs for HomeFeature; run with `just mutate HomeFeature`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/HomeFeature/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: `show`'s check of Task.isCancelled. It only skips a state written after the screen
# has gone, which no one, test or person, can see. Nor the calendar the time is read in: a short
# time ("3:42 PM") is the same in every calendar. Nor the third, smallest figure in the reading's
# ViewThatFits, which only a screen narrower than any the tests render falls back to. Nor the
# logging in `save`'s catches, since tests don't pin logs.
#
# Several tests wait on a gate a mutant never opens (a save that never happens); they fail at the
# suite's one-minute time limit, inside LIMIT.
#
# HomeFeature.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["HomeFeatureTests"]

V = "HomeView.swift"
L = "PressureReadingLabel.swift"

VIEW_LABEL = "PressureReadingLabel(reading, locale: locale, calendar: calendar, timeZone: timeZone)"
TIME_STYLE = "Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)"

MUTANTS = [
    # Each mutant writes its `old` and `new` into the file, so the ones after it count occurrences
    # in the mutated text.
    Mutant("startsunavailable", V, "ViewState.waiting", "ViewState.unavailable"),
    Mutant("readingnotshown", V, "show(.reading(reading))", "", mode="stmt"),
    Mutant("savedinline", V, """group.addTask {
                        await Self.save(reading, to: historyStore)
                    }""", "await Self.save(reading, to: historyStore)", mode="stmt"),
    # The mutant before this one writes a second save; the one inside the child task comes after it.
    Mutant("notsaved", V, "await Self.save(reading, to: historyStore)", "", mode="stmt", nth=1),
    Mutant("savesnothing", V, "[reading]", "[]"),
    Mutant("errornotshown", V, "show(ViewState(error))", "", mode="stmt"),
    Mutant("statenotwritten", V, "state = newState", "", mode="stmt"),
    Mutant("unavailableasnotauthorized", V, "self = .unavailable", "self = .notAuthorized", mode="stmt"),
    # The mutant before this one writes a second `self = .notAuthorized`; the notAuthorized case's comes after it.
    Mutant("notauthorizedasunavailable", V, "self = .notAuthorized", "self = .unavailable", mode="stmt", nth=1),
    Mutant("settingsnotopened", V, "openURL(settings)", "", mode="stmt"),
    Mutant("settingslabelmissing", V, '"Open Settings to turn on Motion & Fitness"', '"Open Settings"'),
    Mutant("readinglabelwrong", V, "label.accessibilityLabel", "label.updated"),
    Mutant("readingunidentified", V, '"pressure"', '"reading"', nth=0),
    Mutant("messageunidentified", V, '"pressure"', '"message"', nth=1),
    Mutant("figurewrong", V, "figure(label.pressure)", "figure(label.unit)", nth=0),
    Mutant("cappedfigurewrong", V, "figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.xxxLarge)",
           "figure(label.unit).dynamicTypeSize(...DynamicTypeSize.xxxLarge)"),
    Mutant("environmentlocaleignored", V, VIEW_LABEL, VIEW_LABEL.replace("locale: locale", 'locale: Locale(identifier: "de_DE")')),
    Mutant("environmenttimezoneignored", V, VIEW_LABEL,
           VIEW_LABEL.replace("timeZone: timeZone", 'timeZone: TimeZone(identifier: "Asia/Tokyo") ?? timeZone')),
    Mutant("notrounded", L, "reading.pressure.converted(to: .hectopascals).value.rounded()", "reading.pressure.converted(to: .hectopascals).value"),
    # The mutant before this one writes a second conversion; the rounded one comes after it.
    Mutant("wrongunit", L, "reading.pressure.converted(to: .hectopascals).value",
           "reading.pressure.converted(to: .kilopascals).value", nth=1),
    Mutant("grouped", L, ".number.grouping(.never).precision(.fractionLength(0))", ".number.precision(.fractionLength(0))"),
    Mutant("timewithseconds", L, TIME_STYLE, TIME_STYLE.replace("time: .shortened", "time: .standard")),
    Mutant("timezoneignored", L, TIME_STYLE, TIME_STYLE.replace("timeZone: timeZone", "timeZone: .gmt")),
    Mutant("timelocaleignored", L, TIME_STYLE, TIME_STYLE.replace("locale: locale", 'locale: Locale(identifier: "en_US")')),
    Mutant("noupdatedprefix", L, '"Updated \\(time)"', '"\\(time)"'),
    Mutant("spokenwithoutname", L, '"Air pressure \\(spokenPressure), updated \\(time)"', '"\\(spokenPressure), updated \\(time)"'),
    Mutant("unitwrong", L, "hectopascals.unit.symbol", '"kPa"'),
]
