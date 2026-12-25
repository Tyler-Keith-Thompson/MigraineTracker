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
# Not planted: the early look's window reaching the episode's own hour (`..<` to `...`). That hour is
# within a day of the episode, so it is never ordinary, and the mutant can't be told from the
# original.
#
# Not planted: an hour in two windows counted twice (`Set(windows.joined())` without the set). The
# rates count days, each a key in a dictionary, so an hour read twice changes no day, and the mutant
# can't be told from the original; the set only spares the calendar a second look at the hour.
#
# Not planted: the history reaching an hour at or past the latest example rather than past it. The
# latest hour holds an example, so the two read every hour without one alike.
#
# Not planted: the near miss's `guard shared >= 2`. With one thing shared a day scores 0 or 1, and a
# near miss needs a score above 0 and short of all, so none is named either way; the guard only
# spares the scan of 90 days of hours.
#
# InsightsModule.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["InsightsModuleTests"]

P = "Exposure+Presence.swift"
D = "Exposure+HealthDetailPresence.swift"
X = "Exposure.swift"
C = "CaseCrossover.swift"
M = "MatchedSet.swift"
B = "PoissonBinomial.swift"
O = "ConditionalOddsRatio.swift"
H = "BenjaminiHochberg.swift"
T = "Certainty.swift"
I = "Insights.swift"
N = "Pattern.swift"
E = "EpisodeCounts.swift"
R = "OrdinaryHours.swift"
W = "HourMatching.swift"
L = "LowAhead.swift"
Y = "WeatherSummary.swift"
Z = "WeatherChange.swift"
EH = "EpisodeHealth.swift"
Q = "WeatherQuantity.swift"

HC = "HunchCheck.swift"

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
    Mutant("dayfallsmaller", X, "6", "5", nth=12),
    Mutant("fastfallsmaller", X, "3", "2", nth=14),
    Mutant("temperaturelarger", X, "5", "6", nth=19),
    Mutant("humiditysmaller", X, "20", "15", nth=16),
    Mutant("rainsmaller", X, "10", "5", nth=8),
    Mutant("airindexsmaller", X, "101", "100", nth=1),
    Mutant("particleslarger", X, "35.5", "36", nth=1),
    Mutant("ozonesmaller", X, "140", "100", nth=1),
    Mutant("pollensmaller", X, "50", "40", nth=4),
    Mutant("shiftsmaller", X, "2", "1", nth=44),
    Mutant("elevationsmaller", X, "500", "300", nth=1),
    Mutant("busysmaller", X, "6", "4", nth=16),
    # The design: which hours are controls, and which are left out.
    Mutant("fewerweeks", C, "[1, 2, 3, 4]", "[1, 2, 3]"),
    Mutant("unpairedkept", C, "guard let before = answer(pair.before), let after = answer(pair.after) else {\n                    return []\n                }\n                return [before, after]", "return [answer(pair.before), answer(pair.after)].compactMap { $0 }", mode="stmt"),
    Mutant("afterleftout", C, "return [before, after]", "return [before]", mode="stmt"),
    Mutant("noexclusion", C, "starts.contains(where: { abs($0.timeIntervalSince(control)) < Self.exclusion })", "false"),
    Mutant("shortexclusion", C, "24 * 60 * 60", "60 * 60"),
    Mutant("fixedweekbefore", C, "calendar.date(byAdding: .day, value: 7 * -weeks, to: start)", "Optional(start.addingTimeInterval(Double(7 * -weeks) * 86_400))"),
    Mutant("fixedweekafter", C, "calendar.date(byAdding: .day, value: 7 * weeks, to: start)", "Optional(start.addingTimeInterval(Double(7 * weeks) * 86_400))"),
    Mutant("hourroundedup", C, "(date.timeIntervalSince1970 / 3_600).rounded(.down)", "(date.timeIntervalSince1970 / 3_600).rounded(.up)"),
    Mutant("emptysetkept", C, "guard !controls.isEmpty else { return nil }", "", mode="stmt"),
    # After unpairedkept, whose new text holds this one's old first.
    Mutant("missingcontrolunexposed", C, "answer(pair.after)", "Optional(answer(pair.after) ?? false)", nth=1),
    Mutant("usableoneside", C, "features[$0.before] != nil && features[$0.after] != nil", "features[$0.before] != nil || features[$0.after] != nil"),
    Mutant("usablewithoutcase", C, "guard let hour = episode.hour, features[hour] != nil else { return false }", "guard episode.hour != nil else { return false }", mode="stmt"),
    # Where each episode stands.
    Mutant("withoutweatherasincomparable", C, "guard let hour = episode.hour, isHeldOrAhead(hour) else { return .withoutWeather }", "guard let hour = episode.hour, isHeldOrAhead(hour) else { return .incomparable }", mode="stmt"),
    Mutant("waitsforlastpair", C, "episode.pairs.first(where: { isHeldOrAhead($0.before) && ($0.afterStart > now || isAhead($0.after)) })", "episode.pairs.last(where: { isHeldOrAhead($0.before) && ($0.afterStart > now || isAhead($0.after)) })"),
    # After waitsforlastpair, whose new text holds each of these three's old first.
    Mutant("waitignoresnow", C, "$0.afterStart > now", "true", nth=1),
    Mutant("waitwithoutweekbefore", C, "isHeldOrAhead($0.before)", "true", nth=1),
    Mutant("afternotawaited", C, "isAhead($0.after)", "false", nth=1),
    Mutant("waitingasincomparable", C, "return .awaitingWeekAfter(usableFrom: max(next.afterStart, now))", "return .incomparable", mode="stmt"),
    Mutant("waitfromthepast", C, "max(next.afterStart, now)", "next.afterStart"),
    # The history not yet reaching an hour.
    Mutant("nothingahead", C, "latestHour.map { hour > $0 } ?? false", "false"),
    Mutant("unreachedasmissing", C, "features[hour] != nil || isAhead(hour)", "features[hour] != nil"),
    # Crowding.
    Mutant("crowdedasincomparable", C, "return .crowded", "return .incomparable", mode="stmt"),
    Mutant("alwayscrowded", C, "free.count < logged.count", "true"),
    # Hours before the person began logging: a pair whose week before predates it is left out.
    Mutant("loggingignored", C, "week.before >= $0", "true"),
    Mutant("loggingreadsweekafter", C, "week.before >= $0", "week.after >= $0"),
    Mutant("toosoonasincomparable", C, "episode.predatesLogging ? .tooSoonAfterLoggingBegan : .incomparable", ".incomparable"),
    Mutant("toosoonuncounted", E, "statuses.filter { $0 == .tooSoonAfterLoggingBegan }.count", "0"),
    Mutant("incomparableleavesouttoosoon", E, "statuses.filter { $0 == .incomparable }.count + crowded + tooSoon", "statuses.filter { $0 == .incomparable }.count + crowded"),
    # The counts while waiting.
    Mutant("moretolognegative", E, "max(0, Insights.episodesNeeded - usable - awaitingWeekAfter.count)", "Insights.episodesNeeded - usable - awaitingWeekAfter.count"),
    # After moretolognegative, whose new text holds this one's old first.
    Mutant("moretologignoreswaiting", E, "Insights.episodesNeeded - usable - awaitingWeekAfter.count", "Insights.episodesNeeded - usable", nth=1),
    Mutant("patternsstartonelate", E, "Insights.episodesNeeded - usable - 1", "Insights.episodesNeeded - usable"),
    Mutant("waitingunsorted", E, "awaitingWeekAfter.sorted()", "awaitingWeekAfter"),
    Mutant("withoutweatheruncounted", E, "statuses.filter { $0 == .withoutWeather }.count", "0"),
    Mutant("crowdeduncounted", E, "statuses.filter { $0 == .crowded }.count", "0"),
    Mutant("incomparableleavesoutcrowded", E, "statuses.filter { $0 == .incomparable }.count + crowded", "statuses.filter { $0 == .incomparable }.count", nth=1),
    # The ordinary days and the early look.
    # First of this file's, so no mutant before it has added a 7 to count.
    Mutant("sixdays", R, "7", "6", nth=1),
    Mutant("lookbackshort", R, "90 * 24", "89 * 24"),
    Mutant("fewdayscount", R, "answers.count >= Self.fewestDays", "answers.count > Self.fewestDays"),
    Mutant("lasthourdecides", R, "answers[hour.day, default: false] || present", "present"),
    Mutant("daysinutc", R, "calendar.startOfDay(for: Date(timeIntervalSince1970: Double(candidate) * 3_600))", "Date(timeIntervalSince1970: (Double(candidate) / 24).rounded(.down) * 86_400)"),
    Mutant("hourscounted", R, "BaseRate(ordinaryDays: answers.count, exposedOrdinaryDays: answers.values.filter { $0 }.count)", "BaseRate(ordinaryDays: ordinary.count, exposedOrdinaryDays: answers.values.filter { $0 }.count)"),
    Mutant("quarterrare", R, "rate.proportion < Self.rareRate", "rate.proportion <= Self.rareRate"),
    Mutant("halfrare", R, "0.25", "0.5"),
    Mutant("absentshown", R, "$0.1.flatMap(exposure.isPresent) == true", "true"),
    Mutant("beforenoneshown", R, "guard !before.isEmpty else { return nil }", "", mode="stmt"),
    Mutant("moresigns", R, "Self.signsShown", "Self.signsShown + 1"),
    Mutant("commonestfirst", R, "first.baseRate.proportion < second.baseRate.proportion", "first.baseRate.proportion > second.baseRate.proportion"),
    Mutant("fewerepisodesfirst", R, "first.episodeStarts.count > second.episodeStarts.count", "first.episodeStarts.count < second.episodeStarts.count"),
    Mutant("episodesignored", R, "first.episodeStarts.count != second.episodeStarts.count", "false"),
    Mutant("tieslaterfirst", R, "first.exposure.order < second.exposure.order", "first.exposure.order > second.exposure.order"),
    Mutant("nearhourskept", R, "!nearEpisodes.contains(candidate)", "true"),
    Mutant("nearwider", R, "abs(Double(candidate) * 3_600 - start.timeIntervalSince1970) < CaseCrossover.exclusion", "abs(Double(candidate) * 3_600 - start.timeIntervalSince1970) < CaseCrossover.exclusion + 3_600"),
    Mutant("ordinaryignoreslogging", R, "candidate >= firstLoggedHour", "true"),
    Mutant("firstloggedhourdown", R, "(moment.timeIntervalSince1970 / 3_600).rounded(.up)", "(moment.timeIntervalSince1970 / 3_600).rounded(.down)"),
    Mutant("lookwithoutweather", R, "features[hour] != nil", "true"),
    Mutant("emptylook", R, "guard !starts.isEmpty else { return nil }", "", mode="stmt"),
    Mutant("pooledlatestonly", R, "starts.compactMap(CaseCrossover.hour(of:))", "starts.prefix(1).compactMap(CaseCrossover.hour(of:))"),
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
    # First of this file's, so the nth counts the file as it stands: a mutant's number written before
    # it (such as __mutant(107)) could hold a 10 of its own.
    Mutant("somefromfive", T, "10", "5", nth=2),
    Mutant("strongfromten", T, "20", "10", nth=2),
    Mutant("stronglowerone", T, "2.0", "1.0"),
    Mutant("somelowerany", T, "oddsRatio.lowerBound > 1", "oddsRatio.lowerBound > 0"),
    # The search, and what the person noted.
    Mutant("fourenough", I, "5", "4", nth=1),
    Mutant("gatecountslogged", I, "counts.usable >= Self.episodesNeeded", "episodes.count >= Self.episodesNeeded"),
    Mutant("lookedonlywaiting", I, "!enough || $0.1.isAwaiting", "$0.1.isAwaiting"),
    Mutant("lookedatall", I, "!enough || $0.1.isAwaiting", "true"),
    Mutant("oldestlookedfirst", I, "starts.sorted(by: >)", "starts.sorted(by: <)"),
    Mutant("morelooks", I, "looked.count < earlyLookEpisodes", "looked.count <= earlyLookEpisodes"),
    Mutant("lookedunchecked", I, "ordinary.canLook(at: start)", "true"),
    Mutant("nearpickkept", I, "!looked.contains(where: { $0.timeIntervalSince(start) < CaseCrossover.exclusion })", "true"),
    Mutant("nodatacounted", I, "guard !sets.isEmpty else { continue }", "", mode="stmt"),
    Mutant("checksnotcancellable", I, "if Task.isCancelled {\n                throw CancellationError()\n            }", "", mode="stmt", nth=0),
    # After checksnotcancellable, whose else block repeats this one's old text first.
    Mutant("lookscancellable", I, "if Task.isCancelled {\n                throw CancellationError()\n            }", "", mode="stmt", nth=1),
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
    # The changes around the latest episodes: which way each goes, from what size, over which span.
    Mutant("notablestrict", Z, "isFall ? size <= -threshold : size >= threshold", "isFall ? size < -threshold : size > threshold"),
    Mutant("humidityasfall", Z, "self != .humidityRose", "true"),
    Mutant("pressurespansix", Q, "12", "6", nth=1),
    Mutant("conditionspanthree", Q, "6", "3", nth=2),
    Mutant("qcsteadysigned", "QuantityChange.swift", "abs(change) < quantity.smallestNotableChange", "change < quantity.smallestNotableChange"),
    Mutant("qcrarestrict", "QuantityChange.swift", "$0.proportion < OrdinaryHours.rareRate", "$0.proportion <= OrdinaryHours.rareRate"),
    Mutant("sharedrarestrict", "SharedChange.swift", "$0.proportion < OrdinaryHours.rareRate", "$0.proportion <= OrdinaryHours.rareRate"),
    Mutant("commonstrict", "SharedChange.swift", "$0.proportion >= Self.commonRate", "$0.proportion > Self.commonRate"),
    # The rarest change on a card.
    Mutant("rarestcommon", "EpisodeWeather.swift", "firstProportion < secondProportion", "firstProportion > secondProportion"),
    Mutant("rarestsmaller", "EpisodeWeather.swift", "first.relativeSize > second.relativeSize", "first.relativeSize < second.relativeSize"),
    Mutant("rareststeady", "EpisodeWeather.swift", "!$0.isSteady && $0.isRare", "$0.isRare"),
    # The person's tenth percentile and the low ahead.
    Mutant("hmpercentilefew", W, "levels.count < Self.fewestPercentileHours", "levels.count < 0"),
    Mutant("hmpercentilemedian", W, "Double(levels.count) * 0.1", "Double(levels.count) * 0.5"),
    Mutant("hmlowlast", W, "level < low", "level <= low"),
    Mutant("hmlowfirsthour", W, "1 ... known", "1 ... min(known, 1)"),
    Mutant("hmweeknarrow", W, "lowHour - Self.halfWeek", "lowHour - 12"),
    Mutant("hmlowestofweekstrict", W, "week.allSatisfy { $0 >= low }", "week.allSatisfy { $0 > low }"),
    Mutant("hmknownoverflow", W, "max(0, min(hours, latestHour - hour))", "max(0, hours)"),
    Mutant("hmcompletealways", L, "hoursKnown >= Self.hours", "hoursKnown > 0"),
    # The changes before and after and their same-hour rates.
    Mutant("hmsteadyrated", W, "steady ? nil : rate(of: change, of: quantity, from: days)", "rate(of: change, of: quantity, from: days)"),
    # The card's change: the largest either way over the summary's window, rated by the ordinary days' largest the same way.
    Mutant("hmcardfirsthour", W, "sizes(of: quantity, from: hour).max(by: { abs($0) < abs($1) })", "sizes(of: quantity, from: hour).first"),
    Mutant("hmcardsigned", W, "sizes(of: quantity, from: hour).max(by: { abs($0) < abs($1) })", "sizes(of: quantity, from: hour).max()"),
    Mutant("hmcardlatesttie", W, "abs($0) < abs($1)", "abs($0) <= abs($1)"),
    Mutant("hmcardrateathour", W, "extreme(of: quantity, falling: falling, from: $0)", "sizes(of: quantity, from: $0).first"),
    Mutant("hmcardratewrongway", W, "change < 0", "change > 0"),
    Mutant("hmcardratewindowstart", W, "isOrdinary($0, through: Self.window)", "isOrdinary($0, through: 0 ... 0)", nth=1),
    Mutant("hmratesign", W, "falling ? $0 <= change : $0 >= change", "falling ? $0 >= change : $0 <= change"),
    Mutant("hmratefewdays", W, "extremes.count >= OrdinaryHours.fewestDays", "extremes.count >= 1"),
    Mutant("hmordinaryneareps", W, "!offsets.contains { nearEpisodes.contains(hour + $0) }", "true"),
    Mutant("hmordinarystartonly", W, "!offsets.contains { nearEpisodes.contains(hour + $0) }", "!nearEpisodes.contains(hour)"),
    Mutant("hmordinaryignoreslogging", W, "firstLoggedHour", "Int.min", nth=2),
    Mutant("hmordinaryloggingwindowend", W, "offsets.lowerBound", "offsets.upperBound"),
    # The window after the logged hour a summary's change may come in.
    Mutant("hmwindowfromnext", W, "0 ... EpisodeWeather.hoursAfter", "1 ... EpisodeWeather.hoursAfter"),
    Mutant("hmwindowshort", W, "0 ... EpisodeWeather.hoursAfter", "0 ... 7"),
    Mutant("hmextremewrongway", W, "falling ? sizes.min() : sizes.max()", "falling ? sizes.max() : sizes.min()"),
    # The summary.
    Mutant("hmmostisany", W, "count * 2 > total", "count > 0"),
    Mutant("hmsharedunnotable", W, "change.isNotable", "{ _ in true }", nth=0),
    Mutant("hmtogetherunshared", W, "allShared && Self.isMost(together, of: starts.count)", "Self.isMost(together, of: starts.count)"),
    Mutant("hmtogetherreadsspan", W, "self.change(of: change.quantity, over: 6, at: hour + offset)", "self.change(of: change.quantity, over: change.quantity.span, at: hour + offset)"),
    Mutant("hmnearmissfloorunsteady", W, "(floors[change] ?? 0) - change.quantity.steadyBelow", "(floors[change] ?? 0)"),
    Mutant("hmnearmissfloorlargest", W, "floors[change] = sizes.map(abs).min()", "floors[change] = sizes.map(abs).max()", mode="stmt"),
    Mutant("hmcheckeddouble", W, "checked += 1", "checked += 2", mode="stmt"),
    Mutant("hmlowunfalling", W, "$0.isNotable && $0.isSettled", "$0.isSettled"),
    Mutant("hmlowunsettled", W, "$0.isNotable && $0.isSettled", "$0.isNotable"),
    Mutant("hmlowtidal", W, "$0.isNotable && $0.isSettled", "$0.keptFalling && $0.isSettled"),
    Mutant("lownotablestrict", L, "fall >= WeatherQuantity.pressure.smallestNotableChange", "fall > WeatherQuantity.pressure.smallestNotableChange"),
    Mutant("hmroseatlow", W, "$0.weather.level > low", "$0.weather.level >= low"),
    Mutant("hmsettledincomplete", L, "isComplete && roseAfter", "roseAfter"),
    Mutant("hmsettledunrisen", L, "isComplete && roseAfter", "isComplete"),
    # The nearest day that matched in part.
    Mutant("hmnearmissfull", W, "parts.count > whole", "true"),
    Mutant("hmnearmissnowhole", W, "whole > 0", "true"),
    Mutant("hmnearmissearliest", W, "(whole, score) > best?.rank ?? (0, 0)", "(whole, score) >= best?.rank ?? (0, 0)"),
    Mutant("hmnearmissneareps", W, "isOrdinary($0, through: 0 ... LowAhead.hours)", "!nearEpisodes.contains($0)"),
    Mutant("hmmatchedlowany", W, "dayLow.keptFalling && dayLow.lowLevel <= lowCeiling + WeatherQuantity.pressure.steadyBelow", "dayLow.keptFalling"),
    Mutant("hmfellbeforerise", W, "(features[candidate]?.weather.twelveHourChange ?? 0) <= -WeatherQuantity.pressure.steadyBelow", "(features[candidate]?.weather.twelveHourChange ?? 0) >= -WeatherQuantity.pressure.steadyBelow"),
    # The smallest change a card names, and the rate left out under it.
    Mutant("smallasstep", W, "quantity.smallestNotableChange", "quantity.steadyBelow", nth=0),
    # Insights carries the weather around the look, counting the early look's events as checked.
    Mutant("hmnoweatheraround", I, "ordinary.baseRates(before: look.starts).count", "0"),
    # When the person began logging, and every part of the analysis told it.
    Mutant("loggingstartlatest", I, "entries.map(\\.start).min()", "entries.map(\\.start).max()"),
    Mutant("crossoverwithoutlogging", I, "CaseCrossover(examples: examples, starts: starts, calendar: calendar, loggingStart: loggingStart)", "CaseCrossover(examples: examples, starts: starts, calendar: calendar)"),
    Mutant("ordinarywithoutlogging", I, "OrdinaryHours(features: design.features, starts: starts, calendar: calendar, loggingStart: loggingStart)", "OrdinaryHours(features: design.features, starts: starts, calendar: calendar)"),
    Mutant("matchingwithoutlogging", I, "HourMatching(features: design.features, starts: starts, calendar: calendar, loggingStart: loggingStart)", "HourMatching(features: design.features, starts: starts, calendar: calendar)"),
    # The Health events: each against its threshold, the person's usual value where it has one.
    Mutant("sleepinclusive", P, "health.sleepHours.map { $0 < limit }", "health.sleepHours.map { $0 <= limit }"),
    Mutant("hrvstrict", P, "level.level <= $0 * share", "level.level < $0 * share"),
    Mutant("hrvabove", P, "level.level <= $0 * share", "level.level >= $0 * share"),
    Mutant("sharewhole", P, "1 - limit / 100", "limit / 100"),
    Mutant("rhrstrict", P, "usual.restingHeartRate.map { level.level >= $0 + limit }", "usual.restingHeartRate.map { level.level > $0 + limit }"),
    Mutant("rhrreadshrv", P, "health.restingHeartRate", "health.heartRateVariability"),
    Mutant("wristnousual", P, "usual.wristTemperature.map { level.level >= $0 + limit }", "usual.wristTemperature.map { _ in level.level >= limit }"),
    # A drink logged answers without a usual value, so whether an hour answers turns on the drinks.
    # Each holds a copy of the original first; drinksmissingasthree's nth=1 names the original's.
    Mutant("drinksloggedwithoutusual", P, "usual.alcoholicBeverages.map { _ in (health.alcoholicBeverages ?? 0) >= limit }", "(health.alcoholicBeverages ?? usual.alcoholicBeverages.map { _ in 0 }).map { $0 >= limit }"),
    Mutant("drinksalwaysanswered", P, "usual.alcoholicBeverages.map { _ in (health.alcoholicBeverages ?? 0) >= limit }", "Optional((health.alcoholicBeverages ?? 0) >= limit)"),
    Mutant("drinksmissingasthree", P, "(health.alcoholicBeverages ?? 0)", "(health.alcoholicBeverages ?? 3)", nth=1),
    Mutant("caffeinewithoutusual", P, "usual.caffeine.map { (health.caffeine ?? 0) >= $0 + limit }", "(health.caffeine ?? 0) >= (usual.caffeine ?? 0) + limit"),
    Mutant("caffeineignoresusual", P, "(health.caffeine ?? 0) >= $0 + limit", "(health.caffeine ?? 0) >= limit"),
    Mutant("stepsstrict", P, "steps <= $0 * share", "steps < $0 * share"),
    Mutant("flowmissingasno", P, "health.menstrualFlowToday", "Optional(health.menstrualFlowToday ?? false)"),
    Mutant("healthunread", P, "healthPresence(in: features)", "Bool?.none"),
    Mutant("detailunread", P, "healthDetailPresence(in: features)", "Bool?.none"),
    # The Health thresholds.
    Mutant("sleepseven", X, "6", "7", nth=17),
    Mutant("hrvten", X, "20", "10", nth=17),
    Mutant("rhrthree", X, "5", "3", nth=27),
    Mutant("wristone", X, "0.5", "1", nth=1),
    Mutant("drinkstwo", X, "3", "2", nth=22),
    Mutant("caffeine100", X, "200", "100", nth=10),
    Mutant("stepsforty", X, "50", "40", nth=6),
    # A flow day compares weeks 1 to 3; every other event all four.
    Mutant("flowallweeks", X, "Self.cyclical.contains(self) ? Array(CaseCrossover.controlWeeks.dropLast()) : CaseCrossover.controlWeeks", "CaseCrossover.controlWeeks"),
    # The copy in flowallweeks' else branch; its new text holds none.
    Mutant("everyeventthreeweeks", X, "Self.cyclical.contains(self) ? Array(CaseCrossover.controlWeeks.dropLast()) : CaseCrossover.controlWeeks", "Array(CaseCrossover.controlWeeks.dropLast())"),
    # A positive ovulation test compares weeks 1 to 3, as a flow day does.
    Mutant("ovulationallweeks", X, "[.menstrualFlow, .positiveOvulationTest]", "[.menstrualFlow]"),
    # MT-98: the events read from Health's detail (Exposure+HealthDetailPresence.swift).
    Mutant("bedtimestrict", D, "health.sleep.bedtimeFromUsual.map { $0 >= limit }", "health.sleep.bedtimeFromUsual.map { $0 > limit }"),
    Mutant("wakingreadsbedtime", D, "health.sleep.wakeTimeFromUsual", "health.sleep.bedtimeFromUsual"),
    Mutant("deepstrict", D, "$0 + usual <= usual * share", "$0 + usual < usual * share"),
    Mutant("deepusualsigned", D, "$0 + usual <= usual * share", "usual - $0 <= usual * share"),
    # The night the hour's own main sleep reads, rather than the one noon reads.
    Mutant("deepreadsthehour", D, "health.sleep.deepSleepFromUsual", "health.sleep.deepSleepHours.map { $0 - usual }"),
    Mutant("breathingreadslevel", D, "health.sleep.breathingDisturbances?.fromUsual", "health.sleep.breathingDisturbances?.value"),
    Mutant("sodiumreadssugar", D, "health.diet.sodium?.fromUsual", "health.diet.sugar?.fromUsual"),
    Mutant("sugarstrict", D, "health.diet.sugar?.fromUsual.map { $0 >= limit }", "health.diet.sugar?.fromUsual.map { $0 > limit }"),
    Mutant("foodgapstrict", D, "health.diet.hoursSinceFood.map { $0 >= limit }", "health.diet.hoursSinceFood.map { $0 > limit }"),
    Mutant("foodgapeveryhour", D, "clock >= Self.firstWakingHour && clock < Self.lastWakingHour", "true"),
    Mutant("foodgapfromafterten", D, "clock >= Self.firstWakingHour", "clock > Self.firstWakingHour"),
    Mutant("foodgapthroughtwentytwo", D, "clock < Self.lastWakingHour", "clock <= Self.lastWakingHour"),
    Mutant("foodgapclockturned", D, "atan2(hourSine, hourCosine) * 12 / .pi + 24", "atan2(hourSine, hourCosine) * 12 / .pi + 12"),
    Mutant("foodgapclockunrounded", D, "(hours * 60).rounded() / 60", "hours"),
    Mutant("waterstrict", D, "water <= $0 * share", "water < $0 * share"),
    Mutant("waterusualreadscaffeine", D, "health.baselines.water", "health.baselines.caffeine"),
    Mutant("pressurestrict", D, "health.vitals.systolicBloodPressure?.fromUsual.map { $0 >= limit }", "health.vitals.systolicBloodPressure?.fromUsual.map { $0 > limit }"),
    # The copy in pressurestrict's else branch.
    Mutant("pressurereadsdiastolic", D, "health.vitals.systolicBloodPressure", "health.vitals.diastolicBloodPressure", nth=1),
    Mutant("glucoseinclusive", D, "health.vitals.bloodGlucose.map { $0 < limit }", "health.vitals.bloodGlucose.map { $0 <= limit }"),
    Mutant("notificationunmeasured", D, "health.vitals.highestHeartRate.map { _ in (health.vitals.highHeartRateEvents ?? 0) > 0 }", "Optional((health.vitals.highHeartRateEvents ?? 0) > 0)"),
    # The copy in notificationunmeasured's else branch.
    Mutant("notificationmissingasone", D, "(health.vitals.highHeartRateEvents ?? 0)", "(health.vitals.highHeartRateEvents ?? 1)", nth=1),
    Mutant("headphonesstrict", D, "health.mind.headphoneAudioExposure.map { $0 >= limit }", "health.mind.headphoneAudioExposure.map { $0 > limit }"),
    Mutant("uvstrict", D, "health.uvIndex.map { $0 >= limit }", "health.uvIndex.map { $0 > limit }"),
    Mutant("ovulationmissingasno", D, "health.cycle.ovulationTestPositive", "Optional(health.cycle.ovulationTestPositive ?? false)"),
    Mutant("prodromeuntracked", D, "health.symptoms.keepsTrack ? health.prodromeSymptoms > 0 : nil", "health.prodromeSymptoms > 0"),
    Mutant("prodromewithoutaches", D, "[fatigue, moodChanges, appetiteChanges, nausea, symptoms.pain]", "[fatigue, moodChanges, appetiteChanges, nausea]"),
    Mutant("prodromewithdizziness", D, "[fatigue, moodChanges, appetiteChanges, nausea, symptoms.pain]", "[fatigue, moodChanges, appetiteChanges, nausea, symptoms.pain, dizziness]"),
    # Their thresholds, each the literal in its case of the switch.
    Mutant("bedtimelarger", X, "1.5", "2.5", nth=3),
    Mutant("deepforty", X, "30", "40", nth=4),
    Mutant("breathingsix", X, "5", "6", nth=35),
    Mutant("sodiumlarger", X, "1_000", "1_100", nth=0),
    Mutant("sugarlarger", X, "50", "60", nth=7),
    Mutant("foodgapseven", X, "6", "7", nth=21),
    Mutant("waterforty", X, "50", "40", nth=8),
    Mutant("pressureeleven", X, "10", "11", nth=15),
    Mutant("glucoselarger", X, "70", "71", nth=3),
    Mutant("headphoneslarger", X, "80", "81", nth=2),
    Mutant("uvseven", X, "6", "7", nth=27),
    Mutant("weeksignored", C, "episode.pairs.filter { weeks.contains($0.weeks) }", "episode.pairs"),
    # MT-88: a hunch the person wrote, checked against their history.
    Mutant("hunchwindowshortafter", HC, "EpisodeWeather.hoursAfter", "EpisodeWeather.hoursAfter - 1"),
    Mutant("hunchwindowshortbefore", HC, "Int(CaseCrossover.exclusion / 3_600)", "Int(CaseCrossover.exclusion / 3_600) - 1"),
    Mutant("hunchheldalways", HC, "answer ? 1 : 0", "1", nth=0),
    Mutant("hunchdayheldalways", HC, "answer ? 1 : 0", "1", nth=1),
    Mutant("hunchepisodewithoutweather", HC, "        guard features[hour] != nil else { return nil }", "", mode="stmt"),
    Mutant("hunchdaysnotordinary", HC, "matching.isOrdinary($0, through: Self.window)", "true"),
    Mutant("hunchunanswereddaycounted", HC, "continue", "answered += 1\n                continue", nth=1, mode="stmt"),
    Mutant("hunchfewestdaysstrict", HC, "answered >= OrdinaryHours.fewestDays", "answered > OrdinaryHours.fewestDays"),
    Mutant("hunchsetsstrict", HC, "sets.count >= Insights.episodesNeeded", "sets.count > Insights.episodesNeeded"),
    Mutant("hunchlastheldearliest", HC, "design.features.keys.sorted(by: >)", "design.features.keys.sorted(by: <)"),
    Mutant("hunchforecastafternow", HC, "$0 >= firstHour", "$0 > firstHour"),
    Mutant("hunchforecastbeforenow", HC, "$0 >= firstHour", "true"),
    Mutant("hunchmissingholds", HC, "value(of: condition, at: hour).map(condition.holds(at:)) ?? false",
           "value(of: condition, at: hour).map(condition.holds(at:)) ?? true"),
    # A window answers only when every condition has a value at half its hours (MT-88 review).
    Mutant("hunchcoveredbyonecondition", HC, "hunch.conditions.allSatisfy({ covers($0, over: hours) })",
           "hunch.conditions.contains(where: { covers($0, over: hours) })"),
    Mutant("hunchcoveredbyanyhour", HC, "HunchCheck.fewestValuedHours", "1"),
    Mutant("hunchcoverageunderhalf", HC, "(window.count + 1) / 2", "window.count / 2"),
    Mutant("hunchairchangereversed", HC, "air.level - then.level", "then.level - air.level"),
    Mutant("hunchairchangeahead", HC, "features[hour - hours]", "features[hour + hours]"),
    Mutant("hunchairdaylevel", HC, "return air.twentyFourHourChange", "return air.level", mode="stmt"),
    # MT-143: the Health figures before an episode whose entry noted stress or poor sleep.
    Mutant("episodehealthstressnosleep", EH, "[.heartRateVariability, .restingHeartRate, .sleep]",
           "[.heartRateVariability, .restingHeartRate]"),
    Mutant("episodehealthpoorsleepnoawake", EH, "[.sleep, .deepSleep, .awake, .bedtime, .wakeTime]",
           "[.sleep, .deepSleep, .bedtime, .wakeTime]"),
    Mutant("episodehealthanytrigger", EH, "[]", "[.sleep]"),
    Mutant("episodehealthnotedunfiltered", EH, "triggers.contains($0) && !HealthFigure.Measure.measures(for: $0).isEmpty",
           "triggers.contains($0)"),
    Mutant("episodehealthemptykept", EH, "        guard !figures.isEmpty else { return nil }", "", mode="stmt"),
    Mutant("episodehealthhrvnousual", EH, "health.heartRateVariability?.level, health.baselines.heartRateVariability",
           "health.heartRateVariability?.level, nil"),
    Mutant("episodehealthrestingusualswapped", EH, "health.restingHeartRate?.level, health.baselines.restingHeartRate",
           "health.restingHeartRate?.level, health.baselines.heartRateVariability"),
    # A missing value read as 0, planted on the sleep's hours: the guard that leaves it out binds the
    # value, which a mutant's switch can't replace.
    Mutant("episodehealthmissingaszero", EH, "(health.sleepHours, nil)", "(health.sleepHours ?? 0, nil)"),
    Mutant("episodehealthnonfiniteusual", EH, "usual.flatMap { $0.isFinite ? $0 : nil }", "usual"),
    Mutant("episodehealthdeepsleepmainnight", EH, "        return (usual + fromUsual, usual)", "        return (sleep.deepSleepHours, usual)",
           mode="stmt"),
    Mutant("episodehealthdeepsleepusualmissing", EH, "            return (sleep.deepSleepHours, nil)",
           "            return (sleep.deepSleepHours, sleep.usualDeepSleepHours)", mode="stmt"),
    Mutant("episodehealthbedtimewake", EH, "(health.sleep.bedtimeFromUsual, nil)", "(health.sleep.wakeTimeFromUsual, nil)"),
    Mutant("episodehealthnotriggersread", I, "episodes.filter { $0.start == start }.reduce(into: Set<Trigger>()) { $0.formUnion($1.triggers.common) }",
           "Set<Trigger>()"),
    Mutant("episodehealthotherhour", I, "features[hour]", "features[hour + 24]"),
]
