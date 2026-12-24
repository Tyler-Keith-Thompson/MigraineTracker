# Planted bugs for PressureHistogramModule; run with `just mutate PressureHistogramModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/PressureHistogramModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole
# statements rather than an expression. Every mutant must be caught; one that survives needs a test,
# or a note here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): gapcountsone. A histogram's buckets run
# without a gap from the lowest to the highest, empty ones included, so every range holds a bucket
# and the count's default is never read.
#
# PressureHistogramModule.pins.json beside this file names the tests that caught each mutant;
# `just mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run
# under a mutant before it counts as caught (120 by default).

TESTS = ["PressureHistogramModuleTests"]

H = "PressureHistogram.swift"
R = "PressureHistogram+Ranges.swift"
# Each range's count, its buckets' summed.
COUNTS_SUMMED = "Dictionary(buckets.enumerated().map { ((firstIndex + $0.offset) / joined, $0.element.count) }, uniquingKeysWith: +)"

EARLIER = "(kept.timestamp, kept.pressure) <= (reading.timestamp, reading.pressure)"
INHG = "Binning(stepsPerUnit: 100, bucketSteps: 3)"
HPA = "Binning(stepsPerUnit: 1, bucketSteps: 1)"
MOST = "buckets.max { $0.count < $1.count }"

MUTANTS = [
    # Each mutant writes its `old` and `new` into the file, so the ones after it count occurrences
    # in the mutated text; the comment on each `nth` says which occurrence it picks.
    # Which readings count.
    Mutant("anysource", H, "$0.source == source", "true"),
    Mutant("damagedcount", H, "Self.countedPressures.contains($0.pressure)", "true"),
    Mutant("zerocounts", H, "Measurement(value: 0, unit: UnitPressure.hectopascals).nextUp", "Measurement(value: 0, unit: UnitPressure.hectopascals)"),
    Mutant("ceilingclosed", H, "Measurement(value: 2_000, unit: UnitPressure.hectopascals)", "Measurement(value: 2_001, unit: UnitPressure.hectopascals)"),
    # Thinning to one reading a stretch.
    Mutant("nothinning", H, "source.sampleSpacing", "TimeInterval(0.001)"),
    Mutant("barometerbyhour", H, "TimeInterval(60)", "TimeInterval(60 * 60)"),
    # The weather's spacing, which comes before the barometer mutant's new text.
    Mutant("weatherbyminute", H, "TimeInterval(60 * 60)", "TimeInterval(60)", nth=0),
    Mutant("stretchrounded", H, "(reading.timestamp.timeIntervalSinceReferenceDate / spacing).rounded(.down)",
           "(reading.timestamp.timeIntervalSinceReferenceDate / spacing).rounded()"),
    Mutant("latestkept", H, EARLIER, "(kept.timestamp, kept.pressure) >= (reading.timestamp, reading.pressure)"),
    Mutant("tiehigher", H, EARLIER, "(kept.timestamp, reading.pressure) <= (reading.timestamp, kept.pressure)"),
    # Binning.
    Mutant("unrounded", H, "(rounded(pressure).value * binning.stepsPerUnit).rounded()",
           "(pressure.converted(to: dimension).value * binning.stepsPerUnit).rounded(.down)"),
    Mutant("inhgwidth", H, INHG, "Binning(stepsPerUnit: 100, bucketSteps: 2)"),
    Mutant("inhgsteps", H, INHG, "Binning(stepsPerUnit: 10, bucketSteps: 3)"),
    Mutant("hpawidth", H, HPA, "Binning(stepsPerUnit: 1, bucketSteps: 2)"),
    Mutant("hpasteps", H, HPA, "Binning(stepsPerUnit: 10, bucketSteps: 1)"),
    Mutant("upperbound", H, "(index + 1) * unit.bucketSteps", "index * unit.bucketSteps"),
    Mutant("gapsfilled", H, "counts[index, default: 0]", "counts[index, default: 1]"),
    Mutant("lowestishighest", H, "steps.min()", "steps.max()"),
    Mutant("countonce", H, "Dictionary(steps.map { ($0 / unit.bucketSteps, 1) }, uniquingKeysWith: +)",
           "Dictionary(steps.map { ($0 / unit.bucketSteps, 1) }, uniquingKeysWith: { first, _ in first })"),
    Mutant("rangefromhighest", H, "unit.measurement(ofSteps: lowest) ... unit.measurement(ofSteps: highest)",
           "unit.measurement(ofSteps: highest) ... unit.measurement(ofSteps: highest)"),
    # The most common bucket.
    Mutant("highesttie", H, MOST, "buckets.max { $0.count <= $1.count }"),
    Mutant("leastcommon", H, MOST, "buckets.min { $0.count < $1.count }"),
    # An hour's estimate passed over once a reading supersedes it (MT-68).
    Mutant("supersedednotremoved", H, "readings\n            .removingSuperseded()", "Array(readings)"),
    # The buckets joined into a chart's few ranges (moved here from HistoryFeature, MT-134).
    # The bucket alone, as a statement mutant would bind `first` inside its if.
    Mutant("rangesofnone", R, "buckets.first", "buckets.last"),
    Mutant("widthskipstwo", R, "[1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000]", "[1, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000]"),
    Mutant("limitexceeded", R, "lastIndex / $0 - firstIndex / $0 + 1 <= max(limit, 1)", "lastIndex / $0 - firstIndex / $0 <= max(limit, 1)"),
    # The second: limitexceeded, before it, wrote a copy into its mutant.
    Mutant("limitofzero", R, "max(limit, 1)", "limit", nth=1),
    Mutant("lastindexoffbyone", R, "firstIndex + buckets.count - 1", "firstIndex + buckets.count"),
    # The whole call, as an argument's label takes no switch.
    Mutant("countslastwins", R, COUNTS_SUMMED, COUNTS_SUMMED.replace("uniquingKeysWith: +", "uniquingKeysWith: { _, last in last }")),
    Mutant("gapcountsone", R, "counts[range, default: 0]", "counts[range, default: 1]"),
    Mutant("upperisnotnext", R, "Double((range + 1) * joined) * width", "Double(range * joined + 1) * width"),
    Mutant("firstindexunrounded", R, "Int((first.lowerBound.value / width).rounded())", "Int(first.lowerBound.value / width)"),
]
