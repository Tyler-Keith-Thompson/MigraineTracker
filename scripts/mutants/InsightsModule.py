# Planted bugs for InsightsModule; run with `just mutate InsightsModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/InsightsModule/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: a pair in the episode's own week (0 among controlWeeks). Both its hours are the
# episode's own, within a day of its start, so the exclusion leaves the pair out as it does any
# control that close to an episode, and the mutant can't be told from the original.
#
# Not planted: PoissonBinomial's `guard count > 0 else { return 1 }`. The chances of every count
# from 0 add up to 1, so the slice it skips gives 1 too.
#
# Many olds below are a bare literal or a phrase that an earlier mutant's text repeats; `nth` picks
# the one meant, counted in the text as the mutants before it leave it.
#
# Not planted: the bisection's bounds and how often it checks for cancellation. Any bounds wide
# enough give the same root to the tests' precision, and any spacing of checks stops a task
# cancelled before it starts at the first; the tolerance, which decides the precision, is planted.
#
# InsightsModule.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["InsightsModuleTests"]

P = "Exposure+Presence.swift"
X = "Exposure.swift"
C = "CaseCrossover.swift"
M = "MatchedSet.swift"
B = "PoissonBinomial.swift"
O = "ConditionalOddsRatio.swift"
H = "BenjaminiHochberg.swift"
T = "Certainty.swift"
I = "Insights.swift"
N = "Pattern.swift"

MUTANTS = [
    # Which way each event reads, and from which value.
    Mutant("fallreadasrise", P, "features.weather.twentyFourHourChange.map { $0 <= -limit }", "features.weather.twentyFourHourChange.map { $0 >= limit }"),
    Mutant("risestrict", P, "features.weather.twentyFourHourChange.map { $0 >= limit }", "features.weather.twentyFourHourChange.map { $0 > limit }", nth=1),
    Mutant("fastfallreadsday", P, "features.weather.threeHourChange", "features.weather.twentyFourHourChange"),
    Mutant("barometerreadsweather", P, "features.barometer?.threeHourChange.map { $0 <= -limit }", "features.weather.threeHourChange.map { $0 <= -limit }"),
    Mutant("barometerrisereadsfall", P, "features.barometer?.threeHourChange.map { $0 >= limit }", "features.barometer?.threeHourChange.map { $0 <= -limit }"),
    Mutant("temperaturefallreadsrise", P, "features.conditions.temperature?.twentyFourHourChange.map { $0 <= -limit }", "features.conditions.temperature?.twentyFourHourChange.map { $0 >= limit }"),
    Mutant("humidityreadstemperature", P, "features.conditions.relativeHumidity?.twentyFourHourChange", "features.conditions.temperature?.twentyFourHourChange"),
    Mutant("gustsreadwind", P, "features.conditions.windGusts?.twelveHourChange", "features.conditions.windSpeed?.twelveHourChange"),
    Mutant("rainreadstwelvehours", P, "features.conditions.precipitation?.twentyFourHourTotal", "features.conditions.precipitation?.twelveHourTotal"),
    Mutant("airstrict", P, "features.airQuality.usAirQualityIndex.map { $0.level >= limit }", "features.airQuality.usAirQualityIndex.map { $0.level > limit }"),
    Mutant("particlesreadpm10", P, "features.airQuality.pm25", "features.airQuality.pm10"),
    Mutant("ozonereadsnitrogen", P, "features.airQuality.ozone", "features.airQuality.nitrogenDioxide"),
    Mutant("pollenmin", P, "features.airQuality.pollenLevels.max()", "features.airQuality.pollenLevels.min()"),
    Mutant("ragweedforgotten", P, "[alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]", "[alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen]"),
    Mutant("shiftoneway", P, "features.travel.timeZoneShiftOverThreeDays.map { abs($0) >= limit }", "features.travel.timeZoneShiftOverThreeDays.map { $0 >= limit }"),
    Mutant("shiftoverday", P, "features.travel.timeZoneShiftOverThreeDays", "features.travel.timeZoneShiftOverDay", nth=1),
    Mutant("elevationoneway", P, "features.travel.elevationChangeOverDay.map { abs($0) >= limit }", "features.travel.elevationChangeOverDay.map { $0 >= limit }"),
    Mutant("busyreadstomorrow", P, "features.schedule.today", "features.schedule.tomorrow"),
    Mutant("daybeforereadstoday", P, "features.schedule.tomorrow", "features.schedule.today", nth=1),
    Mutant("holidaymissingasno", P, "features.time?.isHoliday", "Optional(features.time?.isHoliday ?? false)"),
    # The thresholds.
    Mutant("dayfallsmaller", X, "6", "5", nth=4),
    Mutant("fastfallsmaller", X, "3", "2", nth=7),
    Mutant("temperaturelarger", X, "5", "6", nth=8),
    Mutant("humiditysmaller", X, "20", "15", nth=3),
    Mutant("rainsmaller", X, "10", "5", nth=2),
    Mutant("airindexsmaller", X, "101", "100", nth=1),
    Mutant("particleslarger", X, "35.5", "36", nth=1),
    Mutant("ozonesmaller", X, "140", "100", nth=1),
    Mutant("pollensmaller", X, "50", "40", nth=2),
    Mutant("shiftsmaller", X, "2", "1", nth=25),
    Mutant("elevationsmaller", X, "500", "300", nth=1),
    Mutant("busysmaller", X, "6", "4", nth=8),
    # The design: which hours are controls, and which are left out.
    Mutant("fewerweeks", C, "[1, 2, 3, 4]", "[1, 2, 3]"),
    Mutant("unpairedkept", C, "guard let before = features[pair.before].flatMap(exposure.isPresent),\n                      let after = features[pair.after].flatMap(exposure.isPresent) else {\n                    return []\n                }\n                return [before, after]", "return [features[pair.before].flatMap(exposure.isPresent), features[pair.after].flatMap(exposure.isPresent)].compactMap { $0 }", mode="stmt"),
    Mutant("afterleftout", C, "return [before, after]", "return [before]", mode="stmt"),
    Mutant("noexclusion", C, "!starts.contains(where: { abs($0.timeIntervalSince(control)) < Self.exclusion })", "true"),
    Mutant("shortexclusion", C, "24 * 60 * 60", "60 * 60"),
    Mutant("fixedweek", C, "calendar.date(byAdding: .day, value: 7 * weeks, to: start)", "Optional(start.addingTimeInterval(Double(7 * weeks) * 86_400))"),
    Mutant("hourroundedup", C, "(date.timeIntervalSince1970 / 3_600).rounded(.down)", "(date.timeIntervalSince1970 / 3_600).rounded(.up)"),
    Mutant("emptysetkept", C, "guard !controls.isEmpty else { return nil }", "", mode="stmt"),
    # After unpairedkept, whose new text holds this one's old first.
    Mutant("missingcontrolunexposed", C, "features[pair.after].flatMap(exposure.isPresent)", "Optional(features[pair.after].flatMap(exposure.isPresent) ?? false)", nth=1),
    Mutant("usableoneside", C, "features[$0.before] != nil && features[$0.after] != nil", "features[$0.before] != nil || features[$0.after] != nil"),
    Mutant("usablewithoutcase", C, "guard let hour = episode.episode, features[hour] != nil else { return false }", "guard episode.episode != nil else { return false }", mode="stmt"),
    # The statistic.
    Mutant("caseuncounted", M, "exposedControls + (caseExposed ? 1 : 0)", "exposedControls"),
    Mutant("allexposedinformative", M, "exposed > 0 && exposed < size", "exposed > 0 && exposed <= size"),
    Mutant("chanceinverted", M, "oddsRatio * exposed / (oddsRatio * exposed + Double(size) - exposed)", "exposed / (oddsRatio * exposed + Double(size) - exposed)"),
    Mutant("chanceswapped", B, "log1p(-chance)", "log(chance)"),
    Mutant("logsumdropped", B, "next[count] = Self.logSum(next[count], logProbability + no)", "next[count] = logProbability + no", mode="stmt"),
    Mutant("tiltreversed", B, "logProbability + Double(count) * logOddsRatio", "logProbability - Double(count) * logOddsRatio"),
    Mutant("unnormalized", B, "scaled.map { $0 / total }", "scaled"),
    Mutant("atleaststrict", B, "probabilities[count...]", "probabilities[(count + 1)...]"),
    Mutant("atmoststrict", B, "probabilities[...count]", "probabilities[..<count]"),
    Mutant("uninformativekept", O, "sets.filter(\\.isInformative)", "sets"),
    Mutant("ninetypercent", O, "0.95", "0.90"),
    Mutant("onetailed", O, "(1 - Self.intervalLevel) / 2", "1 - Self.intervalLevel"),
    Mutant("lowerfromnext", O, "distribution.atLeast(exposedCases, logOddsRatio: $0)", "distribution.atLeast(exposedCases + 1, logOddsRatio: $0)"),
    Mutant("upperunbounded", O, "exposedCases == informative.count\n            ? .infinity\n            : try Self.root { tail - distribution.atMost(exposedCases, logOddsRatio: $0) }", "Double.infinity"),
    Mutant("pvalueattwo", O, "distribution.atLeast(exposedCases)", "distribution.atLeast(exposedCases, logOddsRatio: log(2))"),
    Mutant("loosetolerance", O, "1e-12", "1e-2"),
    Mutant("searchnotcancellable", O, "if steps % stepsBetweenChecks == 0, Task.isCancelled {\n                throw CancellationError()\n            }", "", mode="stmt"),
    Mutant("emptyestimatezero", O, "self.init(estimate: 1, lowerBound: 0, upperBound: .infinity, pValue: 1)", "self.init(estimate: 0, lowerBound: 0, upperBound: .infinity, pValue: 0)", mode="stmt"),
    Mutant("rootfallsback", O, "rising(middle) < 0", "rising(middle) > 0"),
    # The correction.
    Mutant("stepdown", H, "order.indices.last { rank in pValues[order[rank]] <= Double(rank + 1) / count * rate }", "order.indices.prefix { rank in pValues[order[rank]] <= Double(rank + 1) / count * rate }.last"),
    Mutant("bonferroni", H, "pValues[order[rank]] <= Double(rank + 1) / count * rate", "pValues[order[rank]] <= rate / count", nth=1),
    Mutant("uncorrected", H, "pValues[order[rank]] <= Double(rank + 1) / count * rate", "pValues[order[rank]] <= rate", nth=1),
    Mutant("rankfromzero", H, "Double(rank + 1) / count * rate", "Double(rank) / count * rate", nth=1),
    Mutant("fivepercent", I, "0.10", "0.05"),
    # How sure.
    Mutant("strongfromten", T, "20", "10", nth=2),
    Mutant("stronglowerone", T, "2.0", "1.0"),
    # After strongfromten, whose new text adds a 10 before this one.
    Mutant("somefromfive", T, "10", "5", nth=3),
    Mutant("somelowerany", T, "oddsRatio.lowerBound > 1", "oddsRatio.lowerBound > 0"),
    # The search, and what the person noted.
    Mutant("fourenough", I, "5", "4", nth=1),
    Mutant("needsmorewrong", I, "search = .needsMoreEpisodes(Self.episodesNeeded - usable)", "search = .needsMoreEpisodes(Self.episodesNeeded)", mode="stmt"),
    Mutant("gatecountslogged", I, "design.usableEpisodes", "episodes.count"),
    Mutant("nodatacounted", I, "guard !sets.isEmpty else { continue }", "", mode="stmt"),
    Mutant("checksnotcancellable", I, "if Task.isCancelled {\n                throw CancellationError()\n            }", "", mode="stmt"),
    Mutant("certaintyignored", I, "first.certainty != second.certainty", "false"),
    Mutant("leastsurefirst", I, "return first.certainty > second.certainty", "return first.certainty < second.certainty", mode="stmt"),
    Mutant("everypatternshown", I, "zip(checked, discoveries).filter(\\.1).map(\\.0)", "checked"),
    Mutant("unsorted", I, "patterns.sorted(by: Pattern.isStronger)", "patterns"),
    Mutant("weakestfirst", I, "first.oddsRatio.lowerBound > second.oddsRatio.lowerBound", "first.oddsRatio.lowerBound < second.oddsRatio.lowerBound"),
    Mutant("triggersbelowfiveskipped", I, "triggers = Self.counts(of: episodes)", "triggers = episodes.count >= Self.episodesNeeded ? Self.counts(of: episodes) : []", mode="stmt"),
    Mutant("namescasesensitive", I, "name.description.folding(options: .caseInsensitive, locale: nil)", "name.description"),
    Mutant("zerocountsshown", I, "listed.filter { $0.episodes > 0 }", "listed"),
    Mutant("tiesreordered", I, "first.offset < second.offset", "first.offset > second.offset"),
    Mutant("countsascending", I, "first.element.episodes > second.element.episodes", "first.element.episodes < second.element.episodes"),
    # The counts a card shows.
    Mutant("exposedepisodesall", N, "exposedEpisodes = sets.filter(\\.caseExposed).count", "exposedEpisodes = sets.count", mode="stmt"),
    Mutant("controlsasexposed", N, "exposedControls = sets.reduce(0) { $0 + $1.exposedControls }", "exposedControls = sets.reduce(0) { $0 + $1.controls }", mode="stmt"),
    Mutant("certaintyfromcontrols", N, "certainty = Certainty(episodes: sets.count, oddsRatio: oddsRatio)", "certainty = Certainty(episodes: sets.reduce(0) { $0 + $1.controls }, oddsRatio: oddsRatio)", mode="stmt"),
]
