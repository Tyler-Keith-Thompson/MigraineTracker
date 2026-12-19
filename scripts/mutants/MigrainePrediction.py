# Planted bugs for MigrainePrediction; run with `just mutate MigrainePrediction`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/MigrainePrediction/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# MigrainePrediction.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

import re

TESTS = ["MigrainePredictionTests"]

L = "LogisticRegression.swift"
S = "StandardScaler.swift"
V = "FeatureVector.swift"
C = "LogisticRegression+Codable.swift"
K = "RiskLevel.swift"
M = "MigraineRisk.swift"
A = "HighRiskAlert.swift"
P = "MigrainePredictor.swift"
RA = "RiskAssessments.swift"

# The weather's conditions in the vector's order, whole, so a mutant can swap two of them.
CONDITIONS = (
    "[\n"
    "                    conditions.temperature, conditions.dewPoint, conditions.apparentTemperature, conditions.relativeHumidity,\n"
    "                    conditions.cloudCover, conditions.windSpeed, conditions.windGusts\n"
    "                ]"
)


def swapped(text, first, second):
    """`text` with the conditions `first` and `second` swapped."""
    return re.sub(rf"conditions\.({first}|{second})\b", lambda m: f"conditions.{second if m.group(1) == first else first}", text)


MUTANTS = [
    # Fitting. Each mutant keeps its `old` beside its `new`, so a later one on the same text picks
    # the original copy with `nth=`.
    Mutant("emptyaccepted", L, "guard !examples.isEmpty else { throw .noExamples }", "", mode="stmt"),
    Mutant("toofewaccepted", L, "guard positives >= Double(Self.minimumMigraineHours) else { throw .tooFewMigraineHours }", "", mode="stmt"),
    Mutant("minimumstrict", L, "positives >= Double(Self.minimumMigraineHours)", "positives > Double(Self.minimumMigraineHours)"),
    # The fourth 24 in the file, after three in doc comments: a minimum as wide as a row with the
    # conditions.
    Mutant("minimumwidth", L, "24", "90", nth=3),
    Mutant("notfiniteaccepted", L, "guard vectors.allSatisfy(\\.isFinite) else { throw .notFinite }", "", mode="stmt"),
    Mutant("missingasnotfinite", V, "$0?.isFinite ?? true", "$0?.isFinite ?? false"),
    Mutant("onelabelnoneaccepted", L, "positives > 0", "positives >= 0"),
    Mutant("onelabelallaccepted", L, "positives < Double(labels.count)", "positives <= Double(labels.count)"),
    Mutant("labelsflipped", L, "$0.label ? 1.0 : 0.0", "$0.label ? 0.0 : 1.0"),
    Mutant("noshuffle", L, "generator.shuffle(&order)", "", mode="stmt"),
    Mutant("seedignored", L, "Xoshiro256StarStar(seed: seed)", "Xoshiro256StarStar(seed: 0)"),
    Mutant("ratefixed", L, "Self.initialLearningRate / Double(epoch + 1)", "Self.initialLearningRate"),
    Mutant("oneepoch", L, "0 ..< Self.epochs", "0 ..< 1"),
    Mutant(
        "ascent", L,
        "weights[column] -= rate * (gradient * row[column] + Self.regularization * weights[column])",
        "weights[column] += rate * (gradient * row[column] + Self.regularization * weights[column])",
        mode="stmt",
    ),
    Mutant("noregularization", L, "gradient * row[column] + Self.regularization * weights[column]", "gradient * row[column]", nth=1),
    Mutant("biasfrozen", L, "bias -= rate * gradient", "", mode="stmt"),
    Mutant("noclassweights", L, "(labels[index] == 1 ? labelWeights.positive : labelWeights.negative) * error", "error"),
    Mutant(
        "classweightsswapped", L,
        "labels[index] == 1 ? labelWeights.positive : labelWeights.negative",
        "labels[index] == 1 ? labelWeights.negative : labelWeights.positive",
    ),
    Mutant("biasdropped", L, "row.indices.reduce(bias) { $0 + weights[$1] * row[$1] }", "row.indices.reduce(0) { $0 + weights[$1] * row[$1] }"),
    Mutant("featuresetignored", L, "FeatureVector($0.features, set: featureSet)", "FeatureVector($0.features, set: .pressure)"),
    Mutant("predictsotherfeatures", L, "FeatureVector(features, set: featureSet)", "FeatureVector(features, set: .pressureAndConditions)"),
    Mutant("sigmoidnegated", L, "1 / (1 + Fdlibm.exp(-score))", "1 / (1 + Fdlibm.exp(score))"),
    Mutant("sigmoidlowbranch", L, "exponential / (1 + exponential)", "1 / (1 + exponential)"),
    # Scaling and missing values.
    Mutant(
        "missingasone", S,
        "vector.values[column].map { (($0 - means[column]) / deviations[column]).clamped(to: Self.limit) } ?? 0",
        "vector.values[column].map { (($0 - means[column]) / deviations[column]).clamped(to: Self.limit) } ?? 1",
    ),
    Mutant("notcentred", S, "($0 - means[column]) / deviations[column]", "$0 / deviations[column]", nth=1),
    Mutant("notscaled", S, "($0 - means[column]) / deviations[column]", "$0 - means[column]", nth=1),
    Mutant("indicatorflipped", S, "$0 == nil ? 1 : 0", "$0 == nil ? 0 : 1"),
    Mutant("emptymeannonzero", S, "isEmpty ? 0 : reduce(0, +) / Double(count)", "isEmpty ? 1 : reduce(0, +) / Double(count)"),
    Mutant("emptydeviationzero", S, "guard !isEmpty else { return nil }", "guard !isEmpty else { return 0 }", mode="stmt"),
    Mutant("zerodeviationkept", S, "deviation >= StandardScaler.smallestDeviation(around: mean) ? deviation : nil", "deviation"),
    Mutant("roundingdeviationkept", S, "deviation >= StandardScaler.smallestDeviation(around: mean)", "deviation > 0"),
    Mutant("epsilonabsolute", S, "1e-9 * Swift.max(1, abs(mean))", "1e-9"),
    Mutant("epsilonnofloor", S, "1e-9 * Swift.max(1, abs(mean))", "1e-9 * abs(mean)"),
    Mutant("notclamped", S, "Swift.min(Swift.max(self, -limit), limit)", "self"),
    Mutant("limitwider", S, "5.0", "6.0"),
    Mutant("clampnoceiling", S, "Swift.min(Swift.max(self, -limit), limit)", "Swift.max(self, -limit)"),
    Mutant("clampnofloor", S, "Swift.min(Swift.max(self, -limit), limit)", "Swift.min(self, limit)"),
    # Numbers that didn't vary over the training.
    Mutant("constantvaluesvary", S, "spreads.map { $0 != nil }", "spreads.map { _ in true }"),
    Mutant("constantindicatorsvary", S, "columns.map { !$0.isEmpty && $0.count < vectors.count }", "columns.map { _ in true }"),
    Mutant("indicatorofnonevaries", S, "!$0.isEmpty && $0.count < vectors.count", "$0.count < vectors.count"),
    Mutant("indicatorofallvaries", S, "!$0.isEmpty && $0.count < vectors.count", "!$0.isEmpty"),
    Mutant("variesunapplied", S, "varies ? number : 0", "number"),
    Mutant(
        "sampledeviation", S,
        "(map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(count)).squareRoot()",
        "(map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(count - 1)).squareRoot()",
    ),
    Mutant("barometerasweather", V, "features.barometer?.values ?? Self.missing(Self.seriesCount)", "features.weather.values"),
    Mutant("precipitationleftout", V, "conditions.precipitation?.values ?? Self.missing(Self.precipitationCount)", "Self.missing(Self.precipitationCount)"),
    Mutant("precipitationasgusts", V, "conditions.precipitation?.values", "conditions.windGusts?.values"),
    # The conditions in the same unit, swapped in pairs, which a test of either's values alone can't
    # tell apart. Expressions first: each wraps the original after its own copy and the one before's,
    # so the one after them on the same text picks the third, the original, with `nth=2`.
    Mutant("humiditycloudcoverswapped", V, CONDITIONS, swapped(CONDITIONS, "relativeHumidity", "cloudCover")),
    Mutant("windgustsswapped", V, CONDITIONS, swapped(CONDITIONS, "windSpeed", "windGusts")),
    Mutant("dewpointastemperature", V, "conditions.dewPoint", "conditions.temperature", nth=2),
    Mutant(
        "conditionchangesswapped", V,
        "[threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
        "[sixHourChange, threeHourChange, twelveHourChange, twentyFourHourChange]",
    ),
    Mutant(
        "precipitationtotalsswapped", V,
        "[lastHour, threeHourTotal, sixHourTotal, twelveHourTotal, twentyFourHourTotal]",
        "[lastHour, sixHourTotal, threeHourTotal, twelveHourTotal, twentyFourHourTotal]",
    ),
    Mutant(
        "levelleftout", V,
        "[level, rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
        "[nil, rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
    ),
    # Decoding.
    Mutant("meanscountunchecked", C, "means.count == count", "true"),
    Mutant("deviationscountunchecked", C, "deviations.count == count", "true"),
    Mutant("variescountunchecked", C, "varies.count == 2 * count", "true"),
    # The second throw, of a set whose numbers don't fit it; the first, of no set, after it.
    Mutant("countmismatchascorrupt", C, "throw FeatureCountMismatch()", "throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: \"\"))", mode="stmt", nth=1),
    Mutant("nosetascorrupt", C, "throw FeatureCountMismatch()", "throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: \"\"))", mode="stmt", nth=0),
    Mutant("weightscountunchecked", C, "weights.count == 2 * count", "true"),
    Mutant("featuresetencodedwrong", C, "try container.encode(featureSet.rawValue, forKey: .featureSet)", "try container.encode(\"pressure\", forKey: .featureSet)", mode="stmt"),
    Mutant("variesencodedwrong", C, "try container.encode(scaler.varies, forKey: .varies)", "try container.encode(scaler.varies.map { _ in true }, forKey: .varies)", mode="stmt"),
    Mutant("infinityaccepted", C, "(means + weights + [bias]).allSatisfy(\\.isFinite)", "true"),
    Mutant("zerodeviationaccepted", C, "$0.isFinite && $0 > 0", "$0.isFinite"),
    Mutant("biasencodedwrong", C, "try container.encode(bias, forKey: .bias)", "try container.encode(0.0, forKey: .bias)", mode="stmt"),
    # Levels.
    Mutant("highcutlower", K, "probability >= Self.highFrom", "probability > Self.moderateFrom"),
    Mutant("highcutstrict", K, "probability >= Self.highFrom", "probability > Self.highFrom"),
    Mutant("moderatecutstrict", K, "probability >= Self.moderateFrom", "probability > Self.moderateFrom"),
    # The once-a-day rule.
    Mutant("alertanylevel", A, "level == .high", "true"),
    Mutant("alertwhilehigh", A, "lastLevel != .high", "true"),
    Mutant("alertnointerval", A, "return now.timeIntervalSince(lastSent) >= Self.minimumInterval", "return true", mode="stmt"),
    Mutant("alertintervalstrict", A, "now.timeIntervalSince(lastSent) >= Self.minimumInterval", "now.timeIntervalSince(lastSent) > Self.minimumInterval"),
    Mutant("alertsentforgotten", A, "sent ? now : lastSent", "lastSent"),
    Mutant("alertsentalways", A, "sent ? now : lastSent", "now"),
    # The predictor.
    Mutant("fittedfromfour", P, "migrainesLogged >= Self.migrainesNeeded", "migrainesLogged >= Self.migrainesNeeded - 1"),
    Mutant("fittedfromsix", P, "migrainesLogged >= Self.migrainesNeeded", "migrainesLogged > Self.migrainesNeeded", nth=1),
    # The statements first, as the expressions after them wrap the text they name; the second's text
    # is then the first's replacement too, and the original comes after it.
    Mutant("toofewmigrainesashours", P, "self = .insufficientData(.migraines(remaining: Self.migrainesNeeded - migrainesLogged))", "self = .insufficientData(.migraineHours)", mode="stmt"),
    Mutant("toofewhoursasmigraines", P, "self = .insufficientData(.migraineHours)", "self = .insufficientData(.migraines(remaining: 0))", mode="stmt", nth=1),
    Mutant("remainingall", P, "Self.migrainesNeeded - migrainesLogged", "Self.migrainesNeeded"),
    Mutant("remainingoffbyone", P, "Self.migrainesNeeded - migrainesLogged", "Self.migrainesNeeded - migrainesLogged - 1"),
    Mutant("predictorseedignored", P, "LogisticRegression(fitting: examples, featureSet: featureSet, seed: seed)", "LogisticRegression(fitting: examples, featureSet: featureSet)"),
    Mutant("conditionsfrom29", P, "migrainesLogged >= Self.conditionFeaturesMigraines", "migrainesLogged >= Self.conditionFeaturesMigraines - 1"),
    Mutant("conditionsfrom31", P, "migrainesLogged >= Self.conditionFeaturesMigraines", "migrainesLogged > Self.conditionFeaturesMigraines", nth=1),
    Mutant("conditionsfromthefirstfit", P, "migrainesLogged >= Self.conditionFeaturesMigraines", "true", nth=1),
    Mutant("conditionsnever", P, "migrainesLogged >= Self.conditionFeaturesMigraines", "false", nth=1),
    Mutant("probabilitylevelignored", M, "RiskLevel(probability: probability)", ".low"),
    Mutant("probabilitydropped", M, "self.probability = probability", "self.probability = 0", mode="stmt"),
    # Each kind's assessment.
    Mutant("unloggedkindunavailable", RA, "assessments[kind] ?? .insufficientData(.migraines(remaining: MigrainePredictor.migrainesNeeded))", "assessments[kind] ?? .unavailable"),
    Mutant("unloggedkindwantsone", RA, "MigrainePredictor.migrainesNeeded", "1"),
    Mutant("unreadablelognodata", RA, "RiskAssessment.unavailable", "RiskAssessment.insufficientData(.migraines(remaining: 5))"),
    Mutant("airqualityleftout", V, "features.airQuality.values.flatMap { $0?.values ?? Self.missing(Self.airQualityValueCount) }", "Self.missing(22)"),
    Mutant("airqualitylevelandchangeswapped", V, "[level, twentyFourHourChange]", "[twentyFourHourChange, level]"),
    Mutant("airqualityfewer", V, "11 * airQualityValueCount", "10 * airQualityValueCount"),
    Mutant("airqualitywidthnotcounted", "FeatureSet.swift", "FeatureVector.pressureCount + FeatureVector.conditionsCount + FeatureVector.airQualityCount", "FeatureVector.pressureCount + FeatureVector.conditionsCount"),
    Mutant(
        "pm10ozoneswapped",
        V,
        "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]",
        "[pm25, ozone, pm10, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]",
    ),
    # The context's columns (FeatureVector.swift, FeatureSet.swift).
    Mutant("contextwidthnotcounted", "FeatureSet.swift", "FeatureVector.contextCount", "0"),
    Mutant("contextoneday", V, "2 * dayLoadCount", "dayLoadCount"),
    Mutant("travelleftout", V, "features.travel.values", "Self.missing(Self.travelCount)"),
    Mutant("shiftsigned", V, "timeZoneShiftOverDay.map(abs)", "timeZoneShiftOverDay"),
    Mutant("elevationsize", V, "elevationChangeOverDay", "elevationChangeOverDay.map(abs)"),
    Mutant("tomorrowastoday", V, "[features.schedule.today, features.schedule.tomorrow]", "[features.schedule.today, features.schedule.today]"),
    Mutant("alldayastimed", V, "Double(allDayEvents)", "Double(timedEvents)"),
    Mutant("booleaninverted", V, "self ? 1 : 0", "self ? 0 : 1"),
    Mutant("hourcosinedropped", V, "[hourSine, hourCosine, weekdaySine, weekdayCosine, isWeekend.number, isHoliday?.number]", "[hourSine, hourSine, weekdaySine, weekdayCosine, isWeekend.number, isHoliday?.number]"),
    # After hourcosinedropped, whose new text holds this one's old first.
    Mutant("unknownholidayasnone", V, "isHoliday?.number", "(isHoliday ?? false).number", nth=1),
    Mutant("sunriseassunset", V, "[dayLengthInHours, sunrise, sunset, isSunUp.number]", "[dayLengthInHours, sunset, sunset, isSunUp.number]"),
    # Health's columns, last and in their order.
    Mutant("healthleftout", V, "features.health.values", "Self.missing(Self.healthCount)"),
    Mutant("healthlevelchangedropped", V, "[$0?.level, $0?.twentyFourHourChange]", "[$0?.level, $0?.level]"),
    Mutant("restingasvariability", V, "[heartRateVariability, restingHeartRate, respiratoryRate, oxygenSaturation, wristTemperature]", "[heartRateVariability, heartRateVariability, respiratoryRate, oxygenSaturation, wristTemperature]"),
    Mutant("stepsasexercise", V, "[steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]", "[exerciseMinutes, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]"),
    Mutant("waterascaffeine", V, "[steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]", "[steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, caffeine]"),
    Mutant("valenceasdays", V, "[menstrualFlowToday?.number, daysSincePeriodStarted, stateOfMindValence]", "[menstrualFlowToday?.number, daysSincePeriodStarted, daysSincePeriodStarted]"),
    # After valenceasdays, whose new text holds this one's old first.
    Mutant("flowinverted", V, "menstrualFlowToday?.number", "menstrualFlowToday.map { $0 ? 0 : 1 }", nth=1),
    Mutant("symptomsreordered", V, "[nausea, dizziness, fatigue, appetiteChanges, moodChanges]", "[dizziness, nausea, fatigue, appetiteChanges, moodChanges]"),
    Mutant("sleepdropped", V, "[sleepHours]", "[Double?.none]"),
]
