# Planted bugs for PressureUnits; run with `just mutate PressureUnits`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/PressureUnits/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: the `?? self` after reading the rounded decimal's digits back as a double in
# PressureUnit.swift. The digits of a finite decimal always read as a double, so the fallback never
# runs and any value there is equivalent. The `return self` for a pressure that isn't finite or is
# beyond Decimal's range is planted (`nonfiniterounded`).
#
# Not planted: the region fallback in TemperatureUnitPreference.swift's `unit`. The test of a
# preference with no pick expects `TemperatureUnit(region: .autoupdatingCurrent)`, which is the
# machine's own region, so a fixed unit planted there is caught on a machine of one region and not
# another. TemperatureUnitTests pins the region rule itself (`regionbycode`, `regioninverted`).
#
# PressureUnits.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["PressureUnitsTests"]

U = "PressureUnit.swift"
F = "PressureFormatStyle.swift"
P = "PressureUnitPreference.swift"
C = "PressureChangeFormatStyle.swift"
TU = "TemperatureUnit.swift"
TP = "TemperatureUnitPreference.swift"

# The number style and the spoken measurement, each a whole expression, so a mutant can drop the
# locale from one.
NUMBER = """FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.fractionLength))
            .locale(locale)"""
SPOKEN = "rounded.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))"
# The change style's number style, with its sign.
SIGNED = """FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.changeFractionLength))
            .sign(strategy: .always(includingZero: false))
            .locale(locale)"""

MUTANTS = [
    # Each mutant writes its `old` and `new` into the file, so the ones after it count occurrences
    # in the mutated text; the comment on each `nth` says which occurrence it picks.
    # The dimension switch's values: the second `.inchesOfMercury` and `.hectopascals` in the file.
    Mutant("inchesdimension", U, ".inchesOfMercury", ".millimetersOfMercury", nth=1),
    Mutant("hectopascalsdimension", U, ".hectopascals", ".kilopascals", nth=1),
    # The fraction lengths: the `2` and `0` after their cases, counted past the digits in the doc
    # comments and in the switches written above.
    Mutant("inchesfractionlength", U, "2", "1", nth=3),
    Mutant("hectopascalsfractionlength", U, "0", "1", nth=3),
    Mutant("notconverted", U, "pressure.converted(to: dimension)", "pressure"),
    Mutant("notrounded", U, "converted.value.rounded(toPlaces: fractionLength)", "converted.value"),
    Mutant("halftoeven", U, ".plain", ".bankers"),
    Mutant("roundeddown", U, ".plain", ".down"),
    Mutant("binaryvalue", U, "Decimal(string: description, locale: Locale(identifier: \"en_US_POSIX\"))", "Optional(Decimal(self))"),
    Mutant("nonfiniterounded", U, "            return self\n", "            return 0\n", mode="stmt"),
    Mutant("digitslocaleignored", F, NUMBER, NUMBER.replace("\n            .locale(locale)", "")),
    # After the mutant above, the style's text is there twice; the second is the one that runs.
    Mutant("grouped", F, ".never", ".automatic", nth=1),
    Mutant("fractionfree", F, ".fractionLength(unit.fractionLength)", ".fractionLength(0 ... 2)", nth=1),
    Mutant("wordslocaleignored", F, SPOKEN, SPOKEN.replace(".locale(locale))", ")")),
    Mutant("wordsabbreviated", F, ".wide", ".abbreviated", nth=1),
    Mutant("symbolasprovided", F, "rounded.unit.symbol", "value.unit.symbol"),
    Mutant("localedropped", F, "PressureFormatStyle(unit: unit, locale: locale)", "self"),
    Mutant("styleunitignored", F, "PressureFormatStyle(unit: unit)", "PressureFormatStyle(unit: .hectopascals)"),
    # A change's fraction lengths, the `2` and `1` of changeFractionLength's switch, counted past every
    # digit above them, the mutants' own switch numbers included.
    Mutant("incheschangefractionlength", U, "2", "3", nth=9),
    Mutant("hectopascalschangefractionlength", U, "1", "0", nth=11),
    Mutant("changenotconverted", U, "change.converted(to: dimension)", "change"),
    Mutant("changenotrounded", U, "converted.value.rounded(toPlaces: changeFractionLength)", "converted.value"),
    Mutant("changelocaleignored", C, SIGNED, SIGNED.replace("\n            .locale(locale)", "")),
    # After the mutant above, the style's text is there twice; the second is the one that runs.
    Mutant("unsigned", C, ".always(includingZero: false)", ".automatic", nth=1),
    Mutant("zerosigned", C, ".always(includingZero: false)", ".always(includingZero: true)", nth=1),
    Mutant("changegrouped", C, ".never", ".automatic", nth=1),
    Mutant("changefractionfree", C, ".fractionLength(unit.changeFractionLength)", ".fractionLength(0 ... 2)", nth=1),
    Mutant("changesymbolasprovided", C, "rounded.unit.symbol", "value.unit.symbol"),
    Mutant("changewordsabbreviated", C, ".wide", ".abbreviated"),
    Mutant("changelocaledropped", C, "PressureChangeFormatStyle(unit: unit, locale: locale)", "self"),
    Mutant("changestyleunitignored", C, "PressureChangeFormatStyle(unit: unit)", "PressureChangeFormatStyle(unit: .hectopascals)"),
    Mutant("defaulthectopascals", P, ".inchesOfMercury", ".hectopascals"),
    Mutant("pickignored", P, "        defaults.set(unit.rawValue, forKey: Self.key)", "", mode="stmt"),
    Mutant("pickunread", P, "defaults.string(forKey: Self.key).flatMap(PressureUnit.init(rawValue:))", "PressureUnit?.none"),
    Mutant("keyrenamed", P, "\"pressureUnit\"", "\"unit\""),
    Mutant("pickuntold", P, "        picks.send(unit)", "", mode="stmt"),
    Mutant("updatesdropped", P, "AsyncStream(unfolding: { try? await subscription.next() })", "AsyncStream<PressureUnit> { $0.finish() }"),
    Mutant("preferencenotcached", P, ".cached", "Scope.unique as Scope"),
    Mutant("notstandarddefaults", P, "Factory { UserDefaults.standard }", "Factory { UserDefaults(suiteName: \"PressureUnitsMutant\") ?? .standard }"),
    Mutant("regioninverted", TU, "region.measurementSystem == .us", "region.measurementSystem != .us"),
    Mutant("regionbycode", TU, "region.measurementSystem == .us", "region.region == .unitedStates"),
    # The dimension switch's values: the third `.fahrenheit` and `.celsius` in the file, past the
    # ternary in init(region:) and each case's own name.
    Mutant("fahrenheitdimension", TU, ".fahrenheit", ".kelvin", nth=2),
    Mutant("celsiusdimension", TU, ".celsius", ".kelvin", nth=2),
    Mutant("temperaturepickignored", TP, "        defaults.set(unit.rawValue, forKey: Self.key)", "", mode="stmt"),
    Mutant("temperaturepickunread", TP, "defaults.string(forKey: Self.key).flatMap(TemperatureUnit.init(rawValue:))", "TemperatureUnit?.none"),
    Mutant("temperaturekeyrenamed", TP, "\"temperatureUnit\"", "\"pressureUnit\""),
    Mutant("temperaturepickuntold", TP, "        picks.send(unit)", "", mode="stmt"),
    Mutant("temperatureupdatesdropped", TP, "AsyncStream(unfolding: { try? await subscription.next() })", "AsyncStream<TemperatureUnit> { $0.finish() }"),
    Mutant("temperaturepreferencenotcached", TP, ".cached", "Scope.unique as Scope"),
    Mutant(
        "temperaturenotstandarddefaults",
        TP,
        "Factory { UserDefaults.standard }",
        "Factory { UserDefaults(suiteName: \"PressureUnitsMutant\") ?? .standard }",
    ),
]
