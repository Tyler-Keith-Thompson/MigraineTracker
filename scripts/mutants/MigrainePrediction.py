# Planted bugs for MigrainePrediction; run with `just mutate MigrainePrediction`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/MigrainePrediction/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none yet; any found are noted beside them.
#
# Not planted: WindowFeature.isAhead's table (a case moved between its lists doesn't build under the
# schemata, as a case label can't take a switch); theFeaturesAheadAreTheNextHoursAndTheLow pins every
# feature's answer. Nor the line search's isFinite dropped: NaN is never >= anything, a log posterior is
# never +inf, and a -inf one passes `>=` only from a start already at -inf, from which the full Newton
# step lands finite (the prior's own pull), so no input tells the two apart; the check stays as the
# rule's statement. Nor a failed line search taking its last, smallest step anyway: with finite
# weights it fails only to rounding at the mode, where a millionth of a step moves nothing a test can
# see, and with a step that isn't finite (a Hessian that doesn't factor, so not at the weights either)
# both throw notFinite. Nor a day missing a feature compared anyway (distance's `guard let` binds, so a stmt
# mutant there wouldn't build); anOrdinaryDayMissingAFeatureNowHoldsIsNotCompared pins it.
#
# Not planted: DayAheadPrecision's day components changed (a Set literal in the schemata's ternary
# doesn't build); onlyTheNewestThatMeetBothMinimumsCount and manyPredictionsOnNineDaysAsk pin the days
# counted.
#
# MigrainePrediction.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

import re

TESTS = ["MigrainePredictionTests"]

B = "BayesianLogisticRegression.swift"
LP = "LaplacePosterior.swift"
CF = "CholeskyFactor.swift"
FP = "FeaturePrior.swift"
S = "StandardScaler.swift"
V = "FeatureVector.swift"
C = "BayesianLogisticRegression+Codable.swift"
K = "RiskLevel.swift"
KS = "RiskLevel+Symbol.swift"
RC = "RiskCertainty.swift"
M = "MigraineRisk.swift"
A = "HighRiskAlert.swift"
Q = "QuietHours.swift"
DP = "DayAheadPredictions.swift"
DPR = "DayAheadPrecision.swift"
QPK = "QuietPeak.swift"
P = "MigrainePredictor.swift"
RA = "RiskAssessments.swift"
MM = "MigraineMatch.swift"
WF = "WindowFeature.swift"

# The weather's conditions in the vector's order, whole, so a mutant can swap two of them.
CONDITIONS = (
    "[\n"
    "            conditions.temperature, conditions.dewPoint, conditions.apparentTemperature, conditions.relativeHumidity,\n"
    "            conditions.cloudCover, conditions.windSpeed, conditions.windGusts\n"
    "        ]"
)


# The rule that tells episodes too close together, whole, so a mutant can ask it of any episode.
CROWDED = (
    "episodeStarts.allSatisfy { start in\n"
    "                Self.sameClockHours(around: start, until: now.hour, calendar: calendar).filter(rules.isOrdinary).count < Self.fewestOrdinaryDays\n"
    "            }"
)

def swapped(text, first, second):
    """`text` with the conditions `first` and `second` swapped."""
    return re.sub(rf"conditions\.({first}|{second})\b", lambda m: f"conditions.{second if m.group(1) == first else first}", text)


MUTANTS = [
    # Fitting.
    Mutant("toofewaccepted", B, "guard examples.count >= Self.minimumHours else { throw .tooFewHours }", "", mode="stmt"),
    Mutant("minimumstrict", B, "examples.count >= Self.minimumHours", "examples.count > Self.minimumHours"),
    Mutant("onelabelnoneaccepted", B, "positives > 0", "positives >= 0"),
    Mutant("onelabelallaccepted", B, "positives < Double(labels.count)", "positives <= Double(labels.count)"),
    Mutant("notfiniteaccepted", B, "guard vectors.allSatisfy(\\.isFinite) else { throw .notFinite }", "", mode="stmt"),
    Mutant("missingasnotfinite", V, "$0?.isFinite ?? true", "$0?.isFinite ?? false"),
    Mutant("labelsflipped", B, "$0.label ? 1.0 : 0.0", "$0.label ? 0.0 : 1.0"),
    Mutant("untempered", B, "$0.weight * Self.observationWeight", "$0.weight"),
    Mutant("exampleweightignored", B, "$0.weight * Self.observationWeight", "Self.observationWeight"),
    Mutant("attacksbyhour", B, "positives * Self.observationWeight", "positives"),
    Mutant("allcolumnsfitted", B, "full.indices.filter { varies[$0] }", "Array(full.indices)"),
    Mutant("nointercept", B, "[1]", "[0]"),
    Mutant("usualfirsthour", B, "usual.reduce(0, +) / Double(usual.count)", "usual[0]"),
    # The predictive risk.
    Mutant("noprobit", B, "mean / (1 + Double.pi * variance / 8).squareRoot()", "mean"),
    Mutant("intervalnarrower", B, "1.2815515655446004", "1.0"),
    Mutant("varianceasdeviation", B, "variance.squareRoot()", "variance"),
    Mutant("intervalnovariance", B, "LogisticFunction.value(at: mean - intervalQuantile * deviation)", "LogisticFunction.value(at: mean)"),
    # The priors.
    Mutant("informedpriorsignored", FP, "informed[column.feature] ?? uninformed", "uninformed"),
    # The table's means of -0.1 are the columns 2, 5, 14 and 15 in that order: the weather's 24-hour
    # fall is the second, the low ahead the fourth.
    Mutant("pressurefallpriorflipped", FP, "-0.1", "0.1", nth=1),
    Mutant("lowaheadpriorflipped", FP, "-0.1", "0.1", nth=3),
    # A group's budget, shared by what varies of it, and the log's own widths.
    Mutant("groupmeandropped", FP, "column.isIndicator ? 0 : informed[column.feature]?.mean ?? 0", "0"),
    Mutant("indicatortakesthemean", FP, "column.isIndicator ? 0 : informed[column.feature]?.mean ?? 0", "informed[column.feature]?.mean ?? 0"),
    Mutant("budgetfixed", FP, "groupVariancePerAttack * attacks / Double(size)", "groupVariancePerAttack / Double(size)"),
    Mutant("budgetnotshared", FP, "groupVariancePerAttack * attacks / Double(size)", "groupVariancePerAttack * attacks"),
    Mutant("budgetuncapped", FP, "min(uninformedDeviation, share.squareRoot())", "share.squareRoot()"),
    Mutant("budgetofeverycolumn", FP, "columns.filter(\\.sharesBudget)", "columns"),
    Mutant("budgetgrouped", FP, "0.00025", "0.0025"),
    Mutant("loggedplaceignored", FP, "column.placeInGroup % loggedPainVariances.count", "0"),
    Mutant("loggedtriggerwide", FP, "loggedTriggerVariance.squareRoot()", "uninformedDeviation"),
    Mutant("interceptpriornarrow", FP, "FeaturePrior(mean: 0, deviation: 10)", "FeaturePrior(mean: 0, deviation: 0.25)"),
    # The first 0.25, the declaration's; interceptpriornarrow's replacement, after it, holds the other.
    Mutant("uninformedwider", FP, "0.25", "1.0", nth=0),
    Mutant("precisionnotsquared", FP, "1 / (deviation * deviation)", "1 / deviation"),
    # Newton's method and the Laplace approximation.
    Mutant("oneiteration", LP, "0 ..< Self.maximumIterations", "0 ..< 1"),
    Mutant("priorgradientsign", LP, "-precisions[$0] * (weights[$0] - means[$0])", "precisions[$0] * (weights[$0] - means[$0])"),
    Mutant("residualflipped", LP, "weight * (labels[index] - probability)", "weight * (probability - labels[index])"),
    Mutant("curvatureunweighted", LP, "weight * probability * (1 - probability)", "probability * (1 - probability)"),
    Mutant("priornotincurvature", LP, "hessian[index * width + index] += precisions[index]", "", mode="stmt"),
    Mutant("sigmoidnegated", LP, "1 / (1 + Fdlibm.exp(-score))", "1 / (1 + Fdlibm.exp(score))"),
    Mutant("sigmoidlowbranch", LP, "exponential / (1 + exponential)", "1 / (1 + exponential)"),
    # The line search: a step kept only when the log posterior is finite and doesn't fall, and a fit
    # that isn't finite refused.
    Mutant("linesearchacceptsworse", LP, "nextValue >= value", "true"),
    Mutant("modenotchecked", LP, "weights.allSatisfy(\\.isFinite)", "true"),
    Mutant("precisionnotchecked", LP, "precision.isValid", "true"),
    Mutant("dotfirstdropped", LP, "indices.reduce(0) { $0 + self[$1] * other[$1] }", "indices.dropFirst().reduce(0) { $0 + self[$1] * other[$1] }"),
    # The Cholesky factor.
    Mutant("choleskynosubtraction", CF, "sum -= factor[rowStart + inner] * factor[columnStart + inner]", "", mode="stmt"),
    Mutant("forwardnodivision", CF, "sum / row[index]", "sum"),
    Mutant("backnolater", CF, "sum -= factor[later * (later + 1) / 2 + row] * result[later]", "", mode="stmt"),
    Mutant("quadraticnotsquared", CF, "$0 + $1 * $1", "$0 + $1"),
    Mutant("validzerodiagonal", CF, "packed[$0 * ($0 + 1) / 2 + $0] > 0", "packed[$0 * ($0 + 1) / 2 + $0] >= 0"),
    Mutant("validinfinite", CF, "packed.allSatisfy(\\.isFinite)", "true"),
    # The rows' own shares of the slope and the Hessian, four at a time.
    Mutant("slopeunweighed", LP, "weight * (labels[index] - probability)", "labels[index] - probability"),
    Mutant("curvatureunweighed", LP, "weight * probability * (1 - probability)", "probability * (1 - probability)"),
    Mutant("valueunweighed", LP, "observationWeights[index] * (labels[index] * score - LaplacePosterior.softplus(score))", "(labels[index] * score - LaplacePosterior.softplus(score))"),
    Mutant("fourthrowdropped", LP, "(third * three[column] + fourth * four[column])", "third * three[column]"),
    Mutant("secondrowdropped", LP, "(first * one[column] + second * two[column])", "first * one[column]"),
    Mutant("batchcurvatureofthefirst", LP, "curvatures[first...]", "curvatures[0...]"),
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
    Mutant("constantindicatorsvary", S, "!$1 && !$0.isEmpty && $0.count < vectors.count", "true"),
    Mutant("indicatorofnonevaries", S, "!$0.isEmpty && $0.count < vectors.count", "$0.count < vectors.count"),
    Mutant("indicatorofallvaries", S, "!$0.isEmpty && $0.count < vectors.count", "!$0.isEmpty"),
    # What the person logged keeps its scale and has no indicator.
    Mutant("loggedcentred", S, "$1 ? 0 : $0", "$0"),
    Mutant("loggedscaled", S, "$1 ? 1 : $0 ?? 1", "$0 ?? 1"),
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
    Mutant("weightscountunchecked", C, "weights.count == width", "true"),
    Mutant("precisioncountunchecked", C, "packed.count == width * (width + 1) / 2", "true"),
    # The second throw, of a set whose numbers don't fit it; the first, of no set, after it.
    Mutant("countmismatchascorrupt", C, "throw FeatureCountMismatch()", "throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: \"\"))", mode="stmt", nth=1),
    Mutant("nosetascorrupt", C, "throw FeatureCountMismatch()", "throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: \"\"))", mode="stmt", nth=0),
    Mutant("infinityaccepted", C, "(means + weights).allSatisfy(\\.isFinite)", "true"),
    Mutant("zerodeviationaccepted", C, "$0.isFinite && $0 > 0", "$0.isFinite"),
    Mutant("invalidfactoraccepted", C, "precision.isValid", "true"),
    Mutant("usualzeroaccepted", C, "usualProbability > 0", "usualProbability >= 0"),
    Mutant("usualoneaccepted", C, "usualProbability < 1", "usualProbability <= 1"),
    Mutant("variesencodedwrong", C, "try container.encode(scaler.varies, forKey: .varies)", "try container.encode(scaler.varies.map { _ in true }, forKey: .varies)", mode="stmt"),
    Mutant("precisionencodedwrong", C, "try container.encode(precision.packed, forKey: .precision)", "try container.encode(precision.packed.map { $0 * 2 }, forKey: .precision)", mode="stmt"),
    Mutant("usualencodedwrong", C, "try container.encode(usualProbability, forKey: .usualProbability)", "try container.encode(0.5, forKey: .usualProbability)", mode="stmt"),
    # Levels, against the usual odds.
    Mutant("highcutlower", K, "ratio >= Self.highFromOddsRatio", "ratio >= Self.moderateFromOddsRatio"),
    Mutant("highcutstrict", K, "ratio >= Self.highFromOddsRatio", "ratio > Self.highFromOddsRatio"),
    Mutant("moderatecutstrict", K, "ratio >= Self.moderateFromOddsRatio", "ratio > Self.moderateFromOddsRatio", nth=1),
    # A usual chance of 1 left unchecked is equivalent: its odds are infinite, so every ratio is 0 or
    # not a number, and low either way.
    Mutant("usualzerounchecked", K, "usualProbability > 0", "usualProbability >= 0"),
    Mutant("oddsasprobability", K, "(probability / (1 - probability)) / (usualProbability / (1 - usualProbability))", "probability / usualProbability"),
    # The symbol and the word every screen and face draws the level with.
    Mutant("lowlooksmoderate", KS, '"checkmark.circle"', '"exclamationmark.circle"'),
    Mutant("highlooksmoderate", KS, '"exclamationmark.triangle.fill"', '"exclamationmark.circle"'),
    Mutant("moderatereadslow", KS, '"Moderate"', '"Low"'),
    # Certainty, from the interval's spread of odds.
    Mutant("strongwider", RC, "3.0", "4.0"),
    Mutant("somewider", RC, "6.0", "7.0"),
    Mutant("earlywider", RC, "12.0", "13.0"),
    Mutant("earlycutinclusive", RC, "spread > Self.earlySpread", "spread >= Self.earlySpread"),
    Mutant("somecutinclusive", RC, "spread > Self.someSpread", "spread >= Self.someSpread"),
    Mutant("strongcutinclusive", RC, "spread > Self.strongSpread", "spread >= Self.strongSpread"),
    Mutant("nanspreadsure", RC, "!spread.isFinite", "false"),
    Mutant("certaintyorderreversed", RC, "allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0", "allCases.firstIndex(of: lhs) ?? 0 > allCases.firstIndex(of: rhs) ?? 0"),
    # The question's rule: once a day, early sign or better, 12 hours after an entry.
    Mutant("alertanylevel", A, "level == .high", "true", nth=0),
    # A spell of high risk asked about once, at its first risk every rule allows.
    Mutant("alertwhilespellsent", A, "!isSpellSent", "true"),
    Mutant("spellanylevel", A, "lastLevel == .high && sentThisSpell", "sentThisSpell"),
    Mutant("spellatturnonly", A, "lastLevel == .high && sentThisSpell", "lastLevel == .high"),
    Mutant("spellkeptwhennothigh", A, "level == .high && (isSpellSent || sent)", "isSpellSent || sent"),
    Mutant("spellforgotten", A, "level == .high && (isSpellSent || sent)", "level == .high && sent"),
    Mutant("spellsentignored", A, "level == .high && (isSpellSent || sent)", "level == .high && isSpellSent"),
    Mutant("recordlosesspell", A, "sentThisSpell ?? self.sentThisSpell", "sentThisSpell ?? false"),
    Mutant("spelldefaultnotasked", A, "self.sentThisSpell = sentThisSpell ?? (lastLevel == .high)", "self.sentThisSpell = sentThisSpell ?? false", mode="stmt"),
    Mutant(
        "spellnotread", A,
        "sentThisSpell = try container.decodeIfPresent(Bool.self, forKey: .sentThisSpell) ?? (lastLevel == .high)",
        "sentThisSpell = lastLevel == .high",
        mode="stmt",
    ),
    Mutant(
        "spellolddefaultnotasked", A,
        "sentThisSpell = try container.decodeIfPresent(Bool.self, forKey: .sentThisSpell) ?? (lastLevel == .high)",
        "sentThisSpell = try container.decodeIfPresent(Bool.self, forKey: .sentThisSpell) ?? false",
        mode="stmt",
    ),
    Mutant("spellalwayswritten", A, "sentThisSpell != (lastLevel == .high)", "true"),
    Mutant("spellneverwritten", A, "sentThisSpell != (lastLevel == .high)", "false"),
    Mutant("alertanycertainty", A, "certainty >= Self.minimumCertainty", "true"),
    Mutant("alertcertaintytoohigh", A, "RiskCertainty.earlySign", "RiskCertainty.someEvidence"),
    Mutant("alertnointerval", A, "return now.timeIntervalSince(lastSent) >= Self.minimumInterval", "return true", mode="stmt"),
    Mutant("alertintervalstrict", A, "now.timeIntervalSince(lastSent) >= Self.minimumInterval", "now.timeIntervalSince(lastSent) > Self.minimumInterval"),
    Mutant("alertafterentry", A, "now.timeIntervalSince(lastEntryStart) < Self.quietAfterEntry", "false"),
    Mutant("alertafterentryinclusive", A, "now.timeIntervalSince(lastEntryStart) < Self.quietAfterEntry", "now.timeIntervalSince(lastEntryStart) <= Self.quietAfterEntry"),
    Mutant("alertfutureentryholds", A, "lastEntryStart <= now", "true", nth=2),
    Mutant("morningfutureentryskips", A, "lastEntryStart <= now", "true", nth=0),
    Mutant("alertsentforgotten", A, "sent ? now : lastSent", "lastSent", nth=0),
    Mutant("alertsentalways", A, "sent ? now : lastSent", "now", nth=0),
    # The record's fields kept by every change of one of them.
    Mutant("recordloseslevel", A, "lastLevel ?? self.lastLevel", "lastLevel ?? nil"),
    Mutant("recordlosesmatch", A, "lastMatched ?? self.lastMatched", "lastMatched ?? nil"),
    Mutant("recordlosespredictions", A, "predictions ?? self.predictions", "predictions ?? DayAheadPredictions()"),
    # The quiet hours' peak and the morning question.
    Mutant("peaklowerreplaces", A, "kept.probability >= peak.probability", "false"),
    Mutant("peakothernightkept", A, "kept.quietSince == peak.quietSince", "true"),
    Mutant("morningwhilequiet", A, "!quietHours.contains(now, in: calendar)", "true"),
    Mutant("morningstalepeak", A, "now.timeIntervalSince(quietPeak.hour) < Self.minimumInterval", "true"),
    Mutant("morningafterovernightentry", A, "lastEntryStart >= quietPeak.quietSince", "false"),
    Mutant("morningignoresquestions", A, "return isOpen(at: now, lastEntryStart: lastEntryStart) ? quietPeak.hour : nil", "return quietPeak.hour", mode="stmt"),
    Mutant("morningkeepspeak", A, "with(lastSent: sent ? now : lastSent, quietPeak: .some(nil))", "with(lastSent: sent ? now : lastSent)"),
    Mutant("morningsentforgotten", A, "with(lastSent: sent ? now : lastSent, quietPeak: .some(nil))", "with(quietPeak: .some(nil))"),
    Mutant("predictionnotrecorded", A, "with(predictions: predictions.recording(hour))", "self"),
    # No prediction while an episode is under way.
    Mutant("predictionafterentry", A, "now.timeIntervalSince(lastEntryStart) < DayAheadPredictions.window", "false"),
    Mutant("predictionafterentryinclusive", A, "now.timeIntervalSince(lastEntryStart) < DayAheadPredictions.window", "now.timeIntervalSince(lastEntryStart) <= DayAheadPredictions.window"),
    Mutant("predictionfutureentryholds", A, "lastEntryStart <= now", "true", nth=1),
    Mutant(
        "predictionsnotread", A,
        "predictions = try container.decodeIfPresent(DayAheadPredictions.self, forKey: .predictions) ?? DayAheadPredictions()",
        "predictions = DayAheadPredictions()",
        mode="stmt",
    ),
    Mutant("peaknotread", A, "quietPeak = try container.decodeIfPresent(QuietPeak.self, forKey: .quietPeak)", "quietPeak = nil", mode="stmt"),
    # The match's alert, kept in the same record.
    Mutant("matchalertunmatched", A, "guard matched, lastMatched != true else { return false }", "guard lastMatched != true else { return false }", mode="stmt"),
    Mutant("matchalertwhilematched", A, "guard matched, lastMatched != true else { return false }", "guard matched else { return false }", mode="stmt"),
    # Before matchalertintervalstrict, whose old text sits inside these: matchalertnevernone's new
    # spells it with distance(to:).
    Mutant("matchalertnointerval", A, "lastMatchSent.map { now.timeIntervalSince($0) >= Self.minimumInterval } ?? true", "true"),
    Mutant("matchalertnevernone", A, "lastMatchSent.map { now.timeIntervalSince($0) >= Self.minimumInterval } ?? true", "lastMatchSent.map { $0.distance(to: now) >= Self.minimumInterval } ?? false"),
    Mutant("matchalertintervalstrict", A, "now.timeIntervalSince($0) >= Self.minimumInterval", "now.timeIntervalSince($0) > Self.minimumInterval"),
    Mutant("matchedforgotten", A, "with(lastMatched: matched, lastMatchSent: sent ? now : lastMatchSent)", "with(lastMatched: lastMatched, lastMatchSent: sent ? now : lastMatchSent)"),
    Mutant("matchsentforgotten", A, "with(lastMatched: matched, lastMatchSent: sent ? now : lastMatchSent)", "with(lastMatched: matched, lastMatchSent: lastMatchSent)"),
    Mutant("matchsentalways", A, "with(lastMatched: matched, lastMatchSent: sent ? now : lastMatchSent)", "with(lastMatched: matched, lastMatchSent: now)"),
    # The quiet hours.
    Mutant("quietstartexclusive", Q, "start <= minute && minute < end", "start < minute && minute < end"),
    Mutant("quietendinclusive", Q, "start <= minute && minute < end", "start <= minute && minute <= end"),
    Mutant("quietcrossingstartexclusive", Q, "minute >= start || minute < end", "minute > start || minute < end"),
    Mutant("quietcrossingendinclusive", Q, "minute >= start || minute < end", "minute >= start || minute <= end"),
    Mutant("quietequalholdsall", Q, "start > end", "start >= end"),
    Mutant("quietstartunchecked", Q, "guard (0 ..< Self.minutesInADay).contains(start) else { throw .startOutOfRange }", "", mode="stmt"),
    Mutant("quietendunchecked", Q, "guard (0 ..< Self.minutesInADay).contains(end) else { throw .endOutOfRange }", "", mode="stmt"),
    Mutant("quietwindowsameday", Q, "calendar.minutePastMidnight(of: date) >= start ? date : calendar.date(byAdding: .day, value: -1, to: date) ?? date", "date"),
    Mutant("quietwindowdaybefore", Q, "calendar.minutePastMidnight(of: date) >= start ? date : calendar.date(byAdding: .day, value: -1, to: date) ?? date", "calendar.date(byAdding: .day, value: -1, to: date) ?? date"),
    # The day-ahead predictions and their scores.
    Mutant("scorewindowendinclusive", DP, "starts[first] < end", "starts[first] <= end"),
    Mutant("scoredbeforeend", DP, "guard end <= now else { return nil }", "guard end < now else { return nil }", mode="stmt"),
    Mutant("scoredearly", DP, "guard end <= now else { return nil }", "", mode="stmt"),
    Mutant("scoreownhourcounts", DP, "$0 >= hour.addingTimeInterval(Self.ownHour)", "$0 >= hour"),
    Mutant("scoreownhourendexclusive", DP, "$0 >= hour.addingTimeInterval(Self.ownHour)", "$0 > hour.addingTimeInterval(Self.ownHour)"),
    Mutant("scoreownhourshorter", DP, "60 * 60", "30 * 60", nth=1),
    Mutant("predictionskeptforever", DP, "latest.timeIntervalSince($0) <= Self.keptFor", "true"),
    Mutant("predictionsuncapped", DP, "Array(recent.suffix(Self.capacity))", "recent"),
    Mutant("predictionsrepeated", DP, "self.hours = Array(Set(hours)).sorted()", "self.hours = hours.sorted()", mode="stmt"),
    # The night's peak: the whole hour on the person's clock, never before the quiet hours began.
    Mutant("peakbeforequiet", QPK, "max(wholeHour, quietSince)", "wholeHour"),
    Mutant("peakatquietstart", QPK, "max(wholeHour, quietSince)", "quietSince"),
    Mutant("peakatnow", QPK, "calendar.dateInterval(of: .hour, for: now)?.start ?? now", "now"),
    Mutant("peakinutc", QPK, "calendar.dateInterval(of: .hour, for: now)?.start ?? now", "Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)"),
    Mutant("peakroundedup", QPK, "calendar.dateInterval(of: .hour, for: now)?.start ?? now", "calendar.dateInterval(of: .hour, for: now)?.end ?? now"),
    # The precision rule.
    Mutant("precisionstrict", DPR, "right * Self.requiredOutOf >= predictions * Self.requiredRight", "right * Self.requiredOutOf > predictions * Self.requiredRight"),
    Mutant("precisionnodayminimum", DPR, "if counted >= Self.minimumPredictions, days.count >= Self.minimumDays { break }", "if counted >= Self.minimumPredictions { break }", mode="stmt"),
    Mutant("precisionnocountminimum", DPR, "if counted >= Self.minimumPredictions, days.count >= Self.minimumDays { break }", "if days.count >= Self.minimumDays { break }", mode="stmt"),
    Mutant("precisionenoughwithoutdays", DPR, "predictions >= Self.minimumPredictions && days >= Self.minimumDays", "predictions >= Self.minimumPredictions"),
    Mutant("precisionoldestfirst", DPR, "$0.hour > $1.hour", "$0.hour < $1.hour"),
    Mutant("precisionwithoutenough", DPR, "isEnough", "true", nth=1),
    # The predictor.
    Mutant("fittedfromnone", P, "migrainesLogged >= Self.migrainesNeeded", "migrainesLogged >= Self.migrainesNeeded - 1"),
    Mutant("fittedfromtwo", P, "migrainesLogged >= Self.migrainesNeeded", "migrainesLogged > Self.migrainesNeeded", nth=1),
    # The statements first, as the expressions after them wrap the text they name; the second's text
    # is then the first's replacement too, and the original comes after it.
    Mutant("toofewmigrainesashours", P, "self = .insufficientData(.migraines(remaining: Self.migrainesNeeded - migrainesLogged))", "self = .insufficientData(.migraineHours)", mode="stmt"),
    Mutant("toofewhoursasmigraines", P, "self = .insufficientData(.migraineHours)", "self = .insufficientData(.migraines(remaining: 0))", mode="stmt", nth=1),
    Mutant("remainingall", P, "Self.migrainesNeeded - migrainesLogged", "Self.migrainesNeeded + 1"),
    # The hours before the person began logging.
    Mutant("loggingstartignored", P, "$0.label || $0.hour >= loggingStart", "true"),
    Mutant("positivesbeforestartdropped", P, "$0.label || $0.hour >= loggingStart", "$0.hour >= loggingStart"),
    Mutant("loggingstartstrict", P, "$0.label || $0.hour >= loggingStart", "$0.label || $0.hour > loggingStart"),
    Mutant("trainableunused", P, "Self.trainable(examples, loggingStart: loggingStart)", "Array(examples)"),
    # A first day of logging told apart from too few hours.
    Mutant("toorecentashours", P, "self = .insufficientData(.loggingTooRecent)", "self = .insufficientData(.migraineHours)", mode="stmt"),
    Mutant("toorecentneverempty", P, "!trainable.isEmpty", "true"),
    # The first $0.label in the file, loggingIsTooRecent's; trainable's come after it.
    Mutant("toorecentanylabel", P, "$0.label", "true", nth=0),
    Mutant("toorecentdayinclusive", P, "$0.hour < dayAfterStart", "$0.hour <= dayAfterStart"),
    Mutant("toorecentnoday", P, "loggingStart.addingTimeInterval(TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)", "Date.distantFuture"),
    # A risk's parts.
    Mutant("levelignored", M, "RiskLevel(probability: median, usualProbability: usualProbability)", ".low"),
    Mutant("usualignored", M, "RiskLevel(probability: median, usualProbability: usualProbability)", "RiskLevel(probability: median, usualProbability: 0.5)"),
    Mutant("levelfrommean", M, "RiskLevel(probability: median, usualProbability: usualProbability)", "RiskLevel(probability: probability, usualProbability: usualProbability)"),
    Mutant("mediandropped", M, "self.median = median", "self.median = probability", mode="stmt"),
    # The second copy, the original: intervalnovariance's replacement, earlier in the file, holds the first.
    Mutant("medianasmean", B, "LogisticFunction.value(at: mean)", "probability", nth=1),
    Mutant("certaintyignored", M, "RiskCertainty(interval: interval)", ".strongPattern"),
    Mutant("probabilitydropped", M, "self.probability = probability", "self.probability = 0", mode="stmt"),
    # Each kind's assessment.
    Mutant("unloggedkindunavailable", RA, "assessments[kind] ?? .insufficientData(.migraines(remaining: MigrainePredictor.migrainesNeeded))", "assessments[kind] ?? .unavailable"),
    Mutant("unloggedkindwantsfive", RA, "MigrainePredictor.migrainesNeeded", "5"),
    Mutant("unreadablelognodata", RA, "RiskAssessment.unavailable", "RiskAssessment.insufficientData(.migraines(remaining: 1))"),
    # The window match.
    Mutant("fewerordinarydays", MM, "distances.count >= MigraineMatch.fewestOrdinaryDays", "distances.count >= 1"),
    Mutant("closersharewider", MM, "0.05", "0.1"),
    Mutant(
        "closershareinclusive", MM,
        "Double(closerOrdinaryDays) < MigraineMatch.closerShare / Double(episodesCompared) * Double(ordinaryDays)",
        "Double(closerOrdinaryDays) <= MigraineMatch.closerShare / Double(episodesCompared) * Double(ordinaryDays)",
    ),
    # The second copy, the original: closershareinclusive's replacement holds the first.
    Mutant("nobonferroni", MM, "MigraineMatch.closerShare / Double(episodesCompared)", "MigraineMatch.closerShare", nth=1),
    Mutant("judgedalone", MM, "episodes.map { $0.judged(among: episodes.count) }", "episodes"),
    Mutant("judgedamongone", MM, "max(1, count)", "1"),
    Mutant("sharedwithoutnow", MM, "values[$0] != nil && now[$0] != nil && spreads[$0] != nil", "values[$0] != nil && spreads[$0] != nil"),
    Mutant("comparesforecastalways", MM, "episodes.contains { $0.features.contains(where: \\.isAhead) }", "true"),
    Mutant("comparesforecastnever", MM, "$0.features.contains(where: \\.isAhead)", "false"),
    Mutant("tiesnotcloser", MM, "$0 <= distance", "$0 < distance"),
    Mutant("distancenotmean", MM, "(squares / Double(indices.count)).squareRoot()", "squares.squareRoot()"),
    Mutant("notstandardised", MM, "(one - other) / spread.deviation", "one - other"),
    Mutant("fewersharedfeatures", MM, "shared.count >= MigraineMatch.fewestSharedFeatures", "shared.count >= 2"),
    Mutant("spreadoftwo", MM, "guard values.count >= MigraineMatch.fewestOrdinaryDays else { return nil }", "", mode="stmt"),
    Mutant("beforeloggingordinary", MM, "guard first >= firstHour, last <= nowHour else { return false }", "guard last <= nowHour else { return false }", mode="stmt"),
    Mutant("afternowordinary", MM, "guard first >= firstHour, last <= nowHour else { return false }", "guard first >= firstHour else { return false }", mode="stmt"),
    # The day's own hour more than a day from every episode, its window free to reach one.
    Mutant("nearanepisodeordinary", MM, "abs($0 - moment) > 86_400", "abs($0 - moment) > 0"),
    Mutant("exactlyadayordinary", MM, "abs($0 - moment) > 86_400", "abs($0 - moment) >= 86_400"),
    # Too close together: only after two weeks of logging, only when no episode has three ordinary days
    # by the rule alone, and never without episodes.
    Mutant("crowdedanyepisode", MM, CROWDED, CROWDED.replace("episodeStarts.allSatisfy", "episodeStarts.contains")),
    # The second copy, the original: crowdedanyepisode's replacement holds the first.
    Mutant("crowdedonlywithnone", MM, "Self.fewestOrdinaryDays", "1", nth=1),
    Mutant("crowdedwithoutlogging", MM, "rules.hasLogged(days: Self.crowdedLoggingDays)", "true"),
    Mutant("crowdedloggingexclusive", MM, "nowHour - firstHour >= days * 24", "nowHour - firstHour > days * 24"),
    Mutant("crowdedwithoutepisodes", MM, "!episodeStarts.isEmpty", "true"),
    Mutant("nevertooclose", MM, "crowded ? .tooCloseTogether : .cannotCompareYet", "MigraineMatch.cannotCompareYet"),
    Mutant("loggingstartrounded", MM, "(loggingStart.timeIntervalSince1970 / 3_600).rounded(.up)", "(loggingStart.timeIntervalSince1970 / 3_600).rounded(.down) - 24"),
    # The fourth 90 in the file, after three in doc comments.
    Mutant("lookbackshorter", MM, "90", "30", nth=3),
    Mutant("nodaysafter", MM, "max(0, Int((now.timeIntervalSince(start) / 86_400).rounded(.up)))", "0"),
    Mutant("driverweak", MM, "agreement >= Self.threshold", "agreement >= 0"),
    Mutant("driversfarapart", MM, "abs(nowScore - episodeScore) <= Self.threshold", "true"),
    Mutant("driveragreementfarther", MM, "min(abs(nowScore), abs(episodeScore))", "max(abs(nowScore), abs(episodeScore))"),
    Mutant("driversweakestfirst", MM, "($1.element.agreement, $0.offset) < ($0.element.agreement, $1.offset)", "($0.element.agreement, $0.offset) < ($1.element.agreement, $1.offset)"),
    Mutant("matchesunfiltered", MM, "episodes.filter(\\.isMatch)", "episodes"),
    Mutant("driversofnomatch", MM, "isMatch ? candidates : []", "candidates"),
    Mutant("lowlevelaschange", WF, "weather.level + $0.change", "$0.change"),
    Mutant("temperaturenextaslast", WF, "\\.forecast.temperature?.sixHourChange", "\\.conditions.temperature?.sixHourChange"),
    Mutant("humiditynextastemperature", WF, "\\.forecast.relativeHumidity?.twentyFourHourChange", "\\.forecast.temperature?.twentyFourHourChange"),
    Mutant("lookupwrongfeature", WF, "Self.keyPaths[self]", "Self.keyPaths[.pressureLowLevel]"),
    # What follows the hour (FeatureVector.swift).
    Mutant("forecastpressureleftout", V, "(forecast.pressure?.values ?? Self.missing(Self.aheadCount))", "Self.missing(Self.aheadCount)"),
    Mutant("lowleftout", V, "[forecast.pressureLow?.change]", "[Double?.none]"),
    Mutant("forecastconditionsswapped", V, "[forecast.temperature, forecast.relativeHumidity]", "[forecast.relativeHumidity, forecast.temperature]"),
    Mutant("aheadchangesswapped", V, "[sixHourChange, twelveHourChange, twentyFourHourChange]", "[twelveHourChange, sixHourChange, twentyFourHourChange]"),
    Mutant("airqualityleftout", V, "features.airQuality.values.flatMap { $0?.values ?? Self.missing(Self.airQualityValueCount) }", "Self.missing(22)"),
    Mutant("airqualitylevelandchangeswapped", V, "[level, twentyFourHourChange]", "[twentyFourHourChange, level]"),
    Mutant(
        "pm10ozoneswapped",
        V,
        "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]",
        "[pm25, ozone, pm10, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]",
    ),
    # The context's columns (FeatureVector.swift).
    Mutant("travelleftout", V, "features.travel.values", "Self.missing(3)"),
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
    Mutant("healthleftout", V, "features.health.values", "Self.missing(88)"),
    Mutant("healthlevelchangedropped", V, "[$0?.level, $0?.twentyFourHourChange]", "[$0?.level, $0?.level]"),
    Mutant("dosesleftout", V, "symptoms + doses", "symptoms + [nil, nil, nil, nil]"),
    Mutant("dosesswapped", V, "[scheduledDoses.map(Double.init), hoursSinceScheduledDose, asNeededDoses.map(Double.init), hoursSinceAsNeededDose]", "[asNeededDoses.map(Double.init), hoursSinceAsNeededDose, scheduledDoses.map(Double.init), hoursSinceScheduledDose]"),
    Mutant("restingasvariability", V, "[heartRateVariability, restingHeartRate, respiratoryRate, oxygenSaturation, wristTemperature]", "[heartRateVariability, heartRateVariability, respiratoryRate, oxygenSaturation, wristTemperature]"),
    Mutant("stepsasexercise", V, "[steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]", "[exerciseMinutes, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]"),
    Mutant("waterascaffeine", V, "[steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]", "[steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, caffeine]"),
    Mutant("valenceasdays", V, "[menstrualFlowToday?.number, daysSincePeriodStarted, stateOfMindValence]", "[menstrualFlowToday?.number, daysSincePeriodStarted, daysSincePeriodStarted]"),
    # After valenceasdays, whose new text holds this one's old first.
    Mutant("flowinverted", V, "menstrualFlowToday?.number", "menstrualFlowToday.map { $0 ? 0 : 1 }", nth=1),
    Mutant("symptomsreordered", V, "[nausea, dizziness, fatigue, appetiteChanges, moodChanges]", "[dizziness, nausea, fatigue, appetiteChanges, moodChanges]"),
    Mutant("sleepdropped", V, "[sleepHours]", "[Double?.none]"),
    # Health's detail (MT-98): after the doses, each part in its order.
    Mutant("detailleftout", V, "self.sleep.values + self.symptoms.values + cycle.values + diet.values + vitals.values + mind.values + [uvIndex]", "[Double?](repeating: nil, count: 59)"),
    # The copy in detailleftout's else branch.
    Mutant("detailcyclebeforesymptoms", V, "self.sleep.values + self.symptoms.values + cycle.values + diet.values + vitals.values + mind.values + [uvIndex]", "self.sleep.values + cycle.values + self.symptoms.values + diet.values + vitals.values + mind.values + [uvIndex]"),
    # The second: detailcyclebeforesymptoms' new text holds the first.
    Mutant("uvdropped", V, "[uvIndex]", "[Double?.none]", nth=1),
    Mutant("fromusualasvalue", V, "[self?.value, self?.fromUsual]", "[self?.value, self?.value]"),
    Mutant("deepasrem", V, "[timeInBedHours, deepSleepHours, remSleepHours, awakeHours, bedtimeFromUsual, wakeTimeFromUsual]", "[timeInBedHours, remSleepHours, deepSleepHours, awakeHours, bedtimeFromUsual, wakeTimeFromUsual]"),
    Mutant("symptomgroupsswapped", V, "[respiratory, digestive, cardiac, pain, hormonal, other]", "[digestive, respiratory, cardiac, pain, hormonal, other]"),
    Mutant("contraceptiveaslactating", V, "contraceptive?.number", "lactating?.number"),
    Mutant("dietinterleaved", V, "amounts.map { $0?.value } + amounts.map { $0?.fromUsual }", "amounts.flatMap { [$0?.value, $0?.fromUsual] }"),
    Mutant("foodhoursdropped", V, "[hoursSinceFood]", "[Double?.none]"),
    Mutant("glucoserangefirst", V, "[bloodGlucose, bloodGlucoseRange, bodyTemperature, walkingHeartRate, highestHeartRate]", "[bloodGlucoseRange, bloodGlucose, bodyTemperature, walkingHeartRate, highestHeartRate]"),
    Mutant("massdropped", V, "[highHeartRateEvents.map(Double.init), vo2Max, physicalEffort, standMinutes, activeEnergy, bodyMassChange]", "[highHeartRateEvents.map(Double.init), vo2Max, physicalEffort, standMinutes, activeEnergy, nil]"),
    Mutant("moodgroupsswapped", V, "[tense, irritable, low, relaxed, aboutWork, aboutHealth]", "[tense, irritable, relaxed, low, aboutWork, aboutHealth]"),
    Mutant("headphonesdropped", V, "[headphoneAudioExposure]", "[Double?.none]"),
    # The match given to a risk.
    Mutant(
        "matchingdropsmatch", M,
        "        MigraineRisk(\n            probability: probability,\n            median: median,\n            interval: interval,\n            usualProbability: usualProbability,\n            migrainesLogged: migrainesLogged,\n            match: match\n        )",
        "        MigraineRisk(\n            probability: probability,\n            median: median,\n            interval: interval,\n            usualProbability: usualProbability,\n            migrainesLogged: migrainesLogged\n        )",
        mode="stmt",
    ),
    Mutant("matchesofcomparisondropped", MM, "comparison.matches", "[EpisodeMatch]()"),
    # The watch's movement, after Health's.
    Mutant("movementleftout", V, "features.movement.values", "Self.missing(4)"),
    Mutant("movementreordered", V, "[movement, stillShare, movementChange, stillShareChange]", "[movement, movementChange, stillShare, stillShareChange]"),
    # What the person logged, last (FeatureVector.swift).
    Mutant("logleftout", V, "features.log.values", "Self.missing(27)"),
    Mutant("logkindsswapped", V, "[kinds[.migraine], kinds[.headache], kinds[.jointPain], kinds[.backPain], kinds[.other]]", "[kinds[.headache], kinds[.migraine], kinds[.jointPain], kinds[.backPain], kinds[.other]]"),
    Mutant("logownlast", V, "[own] + others", "others + [own]"),
    Mutant("logtriggermissing", V, "triggers.map { Double($0[trigger] ?? 0) }", "triggers?[trigger].map(Double.init) ?? 1"),
    Mutant("logtriggersswapped", V, "[\n            .poorSleep, .stress, .alcohol, .caffeine, .skippedMeal, .period, .brightLight, .strongSmell, .other\n        ]", "[\n            .stress, .poorSleep, .alcohol, .caffeine, .skippedMeal, .period, .brightLight, .strongSmell, .other\n        ]"),
    Mutant("logweekasday", V, "Double(lastWeek)", "Double(lastDay)"),
    Mutant("logpastweekcounts", V, "isPastWeek ? 0 : Fdlibm.exp(-halvings * Fdlibm.log(2))", "Fdlibm.exp(-halvings * Fdlibm.log(2))"),
    Mutant("loghalflifetwelve", V, "6.0", "12.0"),
]
