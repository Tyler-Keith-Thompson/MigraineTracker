# Planted bugs for HealthTimelineModule; run with `just mutate HealthTimelineModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/HealthTimelineModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole statements
# rather than an expression. Every mutant must be caught; one that survives needs a test, or a note here
# saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted as equivalent: the seconds
# a calendar's day and week fall back to, which no date a sample can carry reaches, and the sort of a
# week's nights before their mean, which only keeps the sum's last digit from turning on a dictionary's
# order.
#
# HealthTimelineModule.pins.json beside this file names the tests that caught each mutant;
# `just mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run
# under a mutant before it counts as caught (120 by default).

TESTS = ["HealthTimelineModuleTests"]

S = "SleepSession.swift"
U = "UsualValue.swift"
T = "HealthTimeline.swift"

MUTANTS = [
    # What one session is.
    Mutant("threehourgap", S, "2 * 60 * 60", "3 * 60 * 60"),
    Mutant("gapinclusive", S, "record.start.timeIntervalSince(last.interval.end) < gap", "record.start.timeIntervalSince(last.interval.end) <= gap"),
    Mutant("overlapstwice", S, "end.timeIntervalSince(max(last.interval.end, record.start))", "record.duration"),
    Mutant("sessionendslast", S, "max(last.interval.end, record.end)", "record.end"),
    Mutant("unsorted", S, "records.sorted { $0.start < $1.start }", "records"),
    # Which samples count.
    Mutant("nancounts", S, "value.isFinite", "true"),
    Mutant("startunbounded", S, "dates.contains(start)", "true"),
    Mutant("endunbounded", S, "dates.contains(end)", "true"),
    Mutant("endunclipped", T, "min(record.end, span.end)", "record.end"),
    # A day's night.
    Mutant("nolengthisanight", T, "$0.asleep > 0", "$0.asleep >= 0"),
    Mutant("nightbystart", T, "calendar.startOfDay(for: session.interval.end)", "calendar.startOfDay(for: session.interval.start)"),
    Mutant("shortestnight", T, "($0.asleep, $0.interval.end) < ($1.asleep, $1.interval.end)", "($0.asleep, $0.interval.end) > ($1.asleep, $1.interval.end)"),
    Mutant("tieearlier", T, "($0.asleep, $0.interval.end) < ($1.asleep, $1.interval.end)", "$0.asleep < $1.asleep"),
    Mutant("minutesnothours", T, "session.asleep / 3_600", "session.asleep / 60"),
    # A day's heart rate variability.
    Mutant("damagedheartcounts", T, "$0.validInterval != nil", "true"),
    Mutant("sumnotmean", T, "reduce(0, +) / Double(count)", "reduce(0, +)"),
    # Which days count, and what is read for them.
    Mutant("firstdaylate", T, "calendar.startOfDay(for: span.start.addingTimeInterval(-86_400))", "calendar.startOfDay(for: span.start)"),
    Mutant("weekfromspan", T, "calendar.week(of: span.start).start", "calendar.startOfDay(for: span.start)"),
    Mutant("readnodaybefore", T, "first.addingTimeInterval(-86_400)", "first"),
    # The grain.
    Mutant("weekatninetytwo", T, "span.duration > HealthTimeline.longestDailySpan", "span.duration >= HealthTimeline.longestDailySpan"),
    Mutant("neverbyweek", T, "span.duration > HealthTimeline.longestDailySpan", "span.duration > .infinity"),
    # What a moment is told.
    Mutant("nightafteraday", T, "date.timeIntervalSince($0.interval.end) <= 86_400", "true"),
    Mutant("nightdayexclusive", T, "date.timeIntervalSince($0.interval.end) <= 86_400", "date.timeIntervalSince($0.interval.end) < 86_400"),
    Mutant("nightnotstarted", T, "$0.interval.start <= date", "$0.interval.start < date"),
    # What is drawn.
    Mutant("drawnoutside", T, "interval.intersection(with: span)", "Optional(interval)"),
    Mutant("nolengthdrawn", T, "$0.duration > 0", "$0.duration >= 0"),
    Mutant("endsafternow", T, "Swift.min(self.end, end)", "self.end"),
    # What is usual, and what is well below it. Where one mutant's text holds another's, the longer comes
    # first and the shorter picks the original, which the schemata write last.
    Mutant("readnousualdays", T, "calendar.firstUsualDay(before: firstDay(for: span, calendar: calendar))", "firstDay(for: span, calendar: calendar)"),
    Mutant("usualdaysdrawn", T, "filter { $0.days.start >= firstDay }", "self"),
    Mutant("usualfromshown", T, "usual(before: mark.days.start, calendar: calendar)", "shown.usual(before: mark.days.start, calendar: calendar)"),
    Mutant("weekinitsusual", T, "usual(before: week.start, calendar: calendar)", "usual(before: week.end, calendar: calendar)"),
    Mutant("wellbelowwithoutusual", T, "usual.map { value <= $0 * HealthTimeline.wellBelowUsualShare } ?? false", "usual.map { value <= $0 * HealthTimeline.wellBelowUsualShare } ?? true"),
    Mutant("wellbelowexclusive", T, "value <= $0 * HealthTimeline.wellBelowUsualShare", "value < $0 * HealthTimeline.wellBelowUsualShare", nth=1),
    Mutant("twentyninedays", U, "30", "29", nth=2),
    Mutant("sixdays", U, "7", "6", nth=2),
    Mutant("halfisbelow", U, "0.8", "0.75", nth=1),
    Mutant("fewestexclusive", U, "values.count >= HealthTimeline.fewestUsualDays", "values.count > HealthTimeline.fewestUsualDays"),
    Mutant("medianunsorted", U, "filter { $0.days.start >= first && $0.days.start < day }.map(\\.value).sorted()", "filter { $0.days.start >= first && $0.days.start < day }.map(\\.value)"),
    Mutant("ownday", U, "$0.days.start < day", "$0.days.start <= day", nth=1),
    Mutant("firstdayexclusive", U, "$0.days.start >= first", "$0.days.start > first", nth=1),
    Mutant("uppermiddle", U, "(values[middle - 1] + values[middle]) / 2", "values[middle]"),
]
