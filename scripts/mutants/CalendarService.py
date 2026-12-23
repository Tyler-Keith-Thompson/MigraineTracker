# Planted bugs for CalendarService; run with `just mutate CalendarService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/CalendarService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the union's `<=` as `<`, which stops merging spans that only touch. Two spans that
# meet at an instant book the same time whether they are added apart or merged, so it is
# equivalent.
#
# Not planted: DaySpans' `next > start` guard and CalendarDay's `?? 0` fallbacks. Every calendar
# Foundation has moves a day forward and names a date's year, month and day, so neither runs.
#
# Not planted: the merge's `{ _, later in later }`, which keeps either load of a day two months
# both hold. The months meet at a midnight and each covers its own days, so no day is in two, and
# the closure never runs.
#
# Not planted: the `startOfDay` that puts each month's end on a midnight. A month added to a
# midnight is a midnight in every time zone whose clocks don't change at midnight, which the
# simulator's and the Mac's calendars all are; where one does, it keeps the months on whole days.
#
# Not planted: the EventKit adapter in _CalendarEventStore.swift's iOS branch (its store, its
# request and the times it reads off each event). The test host has no calendar entitlement to
# call it with. The two iOS mutants below, `fullaccessrefused` and
# `notdeterminedrefused`, are caught in the simulator (CalendarServiceTests is in
# SIMULATOR_TESTS), which runs the status translation's tests.
#
# CalendarService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["CalendarServiceTests"]

L = "CalendarLoad.swift"
S = "CalendarService.swift"
D = "CalendarDay.swift"
E = "_CalendarEventStore.swift"
U = "CalendarUsePreference.swift"

MUTANTS = [
    # A day's load (CalendarLoad.swift).
    Mutant("alldayastimed", L, "event.isAllDay", "false"),
    Mutant("timedasallday", L, "event.isAllDay", "true", nth=0),
    Mutant("alldaynotcounted", L, "allDay[index] += 1", "", mode="stmt"),
    Mutant("timedcountasallday", L, "timed[index].count", "allDay[index]"),
    Mutant("hoursinminutes", L, "timed[index].unionLength / 3_600", "timed[index].unionLength / 60"),
    Mutant("unclipped", L, "days.clip(event, to: index)", "event.start ... max(event.start, event.end)"),
    Mutant("clipstartignored", L, "max(event.start, starts[index])", "event.start"),
    Mutant("clipendignored", L, "min(event.end, starts[index + 1])", "event.end"),
    Mutant("firstdayonestart", L, "$0 > event.start", "$0 >= event.start"),
    Mutant("zerolengthdropped", L, "starts[first] <= event.start ? first ..< first + 1 : first ..< first", "first ..< first"),
    Mutant("lastdayendinclusive", L, "$0 >= event.end", "$0 > event.end"),
    Mutant("lastdayafterend", L, "first ..< max(first, afterLast)", "first ..< min(count, max(first, afterLast) + 1)"),
    Mutant("outsideafterlastcounted", L, "guard first < count else { return count ..< count }", "", mode="stmt"),
    Mutant("lastdaymissing", L, "interval.duration > 0 ? interval.end.addingTimeInterval(-1) : interval.start", "interval.start", nth=0),
    Mutant("emptyspanoneday", L, "start <= last", "start < last"),
    Mutant("unionsum", L, "span.lowerBound <= open.upperBound", "false"),
    Mutant("nestedshortens", L, "Swift.max(open.upperBound, span.upperBound)", "span.upperBound"),
    Mutant("lastspandropped", L, "total + (current.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0)", "total"),
    Mutant("unsorted", L, "sorted(by: { $0.lowerBound < $1.lowerBound })", "self"),
    # The service (CalendarService.swift).
    # The access mutants first, while `store.access` occurs three times: the property's, the
    # answer's and the load's guard.
    Mutant("accessfixed", S, "store.access", ".allowed", nth=0),
    Mutant("answerfixed", S, "store.access", ".allowed", nth=1),
    Mutant("loadwithoutaccess", S, "store.access == .allowed", "true"),
    Mutant("notdeterminedreads", S, "store.access == .allowed", "store.access != .refused", nth=0),
    Mutant("notwholedays", S, "calendar.startOfDay(for: interval.start)", "interval.start"),
    Mutant("lastdaycut", S, "Self.endOfDay(holding: interval, in: calendar)", "interval.end"),
    Mutant("endofdayinclusive", S, "interval.duration > 0 ? interval.end.addingTimeInterval(-1) : interval.start", "interval.end"),
    Mutant("requestnotmade", S, "try await store.requestAccess()", "", mode="stmt"),
    # A month at a time (CalendarService.swift).
    Mutant("onechunk", S, "next > start ? min(next, days.end) : days.end", "days.end"),
    Mutant("chunkcoverswholespan", S, "CalendarLoad(events: events, covering: month, calendar: calendar)", "CalendarLoad(events: events, covering: days, calendar: calendar)"),
    Mutant("cancellationunchecked", S, "try Task.checkCancellation()", "", mode="stmt"),
    Mutant("twomonthsaread", S, "calendar.date(byAdding: .month, value: 1, to: start)", "calendar.date(byAdding: .month, value: 2, to: start)"),
    # The day an instant falls on (CalendarDay.swift).
    Mutant("dayorderbymonthfirst", D, "(lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)", "(lhs.month, lhs.year, lhs.day) < (rhs.month, rhs.year, rhs.day)"),
    # EventKit's statuses (_CalendarEventStore.swift's iOS branch, caught in the simulator).
    Mutant("fullaccessrefused", E, ".allowed", ".refused"),
    Mutant("notdeterminedrefused", E, ".notDetermined", ".refused", nth=1),
    Mutant("restrictedrefused", E, "self = .restricted", "self = .refused"),
    # The app's own switch (CalendarService.swift): read before the access, so off asks the store
    # nothing. The statement first, while the guard's condition occurs once.
    Mutant("switchignored", S, "            guard use.isOn else { return nil }", "", mode="stmt"),
    Mutant("switchinverted", S, "use.isOn", "!use.isOn"),
    # The switch itself (CalendarUsePreference.swift).
    Mutant("switchoffbydefault", U, "defaults.object(forKey: Self.key) as? Bool ?? true", "defaults.object(forKey: Self.key) as? Bool ?? false"),
    Mutant("switchoffnotkept", U, "        defaults.set(false, forKey: Self.key)", "", mode="stmt"),
    Mutant("switchonnotkept", U, "        defaults.set(true, forKey: Self.key)", "", mode="stmt"),
    Mutant("switchoffnottold", U, "        changes.send(false)", "", mode="stmt"),
    Mutant("switchontoldoff", U, "        changes.send(true)", "        changes.send(false)", mode="stmt"),
    Mutant("switchkeyrenamed", U, "\"calendarUse\"", "\"calendarUsed\""),
    Mutant("switchupdatesnone", U, "try? await subscription.next()", "Bool?.none"),
]
