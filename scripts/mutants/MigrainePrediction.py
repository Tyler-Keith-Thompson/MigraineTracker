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

TESTS = ["MigrainePredictionTests"]

L = "LogisticRegression.swift"
S = "StandardScaler.swift"
V = "FeatureVector.swift"
C = "LogisticRegression+Codable.swift"
K = "RiskLevel.swift"
D = "PressureDropRule.swift"
A = "HighRiskAlert.swift"
P = "MigrainePredictor.swift"

MUTANTS = [
    # Fitting. Each mutant keeps its `old` beside its `new`, so a later one on the same text picks
    # the original copy with `nth=`.
    Mutant("emptyaccepted", L, "guard !examples.isEmpty else { throw .noExamples }", "", mode="stmt"),
    Mutant("toofewaccepted", L, "guard positives >= Double(Self.minimumMigraineHours) else { throw .tooFewMigraineHours }", "", mode="stmt"),
    Mutant("minimumstrict", L, "positives >= Double(Self.minimumMigraineHours)", "positives > Double(Self.minimumMigraineHours)"),
    # The fourth 24 in the file, after three in comments.
    Mutant("minimumwidth", L, "24", "StandardScaler.width", nth=3),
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
    Mutant("biasdropped", L, "zip(weights, row).reduce(bias) { $0 + $1.0 * $1.1 }", "zip(weights, row).reduce(0) { $0 + $1.0 * $1.1 }"),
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
    Mutant("emptydeviationzero", S, "guard !isEmpty else { return 1 }", "guard !isEmpty else { return 0 }", mode="stmt"),
    Mutant("zerodeviationkept", S, "deviation >= StandardScaler.smallestDeviation(around: mean) ? deviation : 1", "deviation"),
    Mutant("roundingdeviationkept", S, "deviation >= StandardScaler.smallestDeviation(around: mean)", "deviation > 0"),
    Mutant("epsilonabsolute", S, "1e-9 * Swift.max(1, abs(mean))", "1e-9"),
    Mutant("epsilonnofloor", S, "1e-9 * Swift.max(1, abs(mean))", "1e-9 * abs(mean)"),
    Mutant("notclamped", S, "Swift.min(Swift.max(self, -limit), limit)", "self"),
    Mutant("limitwider", S, "5.0", "6.0"),
    Mutant("clampnoceiling", S, "Swift.min(Swift.max(self, -limit), limit)", "Swift.max(self, -limit)"),
    Mutant("clampnofloor", S, "Swift.min(Swift.max(self, -limit), limit)", "Swift.min(self, limit)"),
    Mutant(
        "sampledeviation", S,
        "(map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(count)).squareRoot()",
        "(map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(count - 1)).squareRoot()",
    ),
    Mutant("barometerasweather", V, "features.barometer?.values ?? Self.missing(Self.pressureCount)", "features.weather.values"),
    Mutant("precipitationleftout", V, "conditions.precipitation?.values ?? Self.missing(Self.conditionCount)", "Self.missing(Self.conditionCount)"),
    Mutant("precipitationasgusts", V, "conditions.precipitation?.values", "conditions.windGusts?.values"),
    Mutant("dewpointastemperature", V, "conditions.dewPoint", "conditions.temperature"),
    Mutant(
        "conditionlevelleftout", V,
        "[level, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
        "[nil, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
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
    Mutant("meanscountunchecked", C, "means.count == FeatureVector.count", "true"),
    Mutant("deviationscountunchecked", C, "deviations.count == FeatureVector.count", "true"),
    Mutant("countmismatchascorrupt", C, "throw FeatureCountMismatch()", "throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: \"\"))", mode="stmt"),
    Mutant("weightscountunchecked", C, "weights.count == StandardScaler.width", "true"),
    Mutant("infinityaccepted", C, "(means + weights + [bias]).allSatisfy(\\.isFinite)", "true"),
    Mutant("zerodeviationaccepted", C, "$0.isFinite && $0 > 0", "$0.isFinite"),
    Mutant("biasencodedwrong", C, "try container.encode(bias, forKey: .bias)", "try container.encode(0.0, forKey: .bias)", mode="stmt"),
    # Levels and the rule.
    Mutant("highcutlower", K, "probability >= Self.highFrom", "probability > Self.moderateFrom"),
    Mutant("highcutstrict", K, "probability >= Self.highFrom", "probability > Self.highFrom"),
    Mutant("moderatecutstrict", K, "probability >= Self.moderateFrom", "probability > Self.moderateFrom"),
    Mutant("dropstrict", D, "$0 <= -drop", "$0 < -drop"),
    Mutant("dropsign", D, "$0 <= -drop", "$0 >= drop"),
    Mutant(
        "ruleonlythreehours", D,
        "[rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
        "[threeHourChange]",
    ),
    Mutant(
        "rulenot24", D,
        "[rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]",
        "[rateOfChange, threeHourChange, sixHourChange, twelveHourChange]",
    ),
    # The once-a-day rule.
    Mutant("alertanylevel", A, "level == .high", "true"),
    Mutant("alertwhilehigh", A, "lastLevel != .high", "true"),
    Mutant("alertnointerval", A, "return now.timeIntervalSince(lastSent) >= Self.minimumInterval", "return true", mode="stmt"),
    Mutant("alertintervalstrict", A, "now.timeIntervalSince(lastSent) >= Self.minimumInterval", "now.timeIntervalSince(lastSent) > Self.minimumInterval"),
    Mutant("alertsentforgotten", A, "sent ? now : lastSent", "lastSent"),
    Mutant("alertsentalways", A, "sent ? now : lastSent", "now"),
    # The predictor.
    Mutant("ruleuntilfour", P, "migrainesLogged >= Self.migrainesNeeded", "migrainesLogged >= Self.migrainesNeeded - 1"),
    Mutant("ruleuntilsix", P, "migrainesLogged >= Self.migrainesNeeded", "migrainesLogged > Self.migrainesNeeded", nth=1),
    Mutant("predictorseedignored", P, "LogisticRegression(fitting: examples, seed: seed)", "LogisticRegression(fitting: examples)"),
    Mutant("probabilitylevelignored", P, "RiskLevel(probability: probability)", ".low"),
]
