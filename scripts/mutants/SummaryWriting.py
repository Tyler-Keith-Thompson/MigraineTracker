# Planted bugs for SummaryWriting; run with `just mutate SummaryWriting`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/SummaryWriting/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: _SummaryLanguageModel, which calls Apple's on-device language model. No test calls
# the real model (SummaryWriterTests mock the SummaryLanguageModel seam), so a mutant there could
# not be caught.
#
# SummaryWriting.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["SummaryWritingTests"]

D = "SummaryDraft.swift"
W = "_SummaryWriter.swift"

MUTANTS = [
    # Blank words, numbers, months, units and claims.
    Mutant("blankaccepted", D, "!words.allSatisfy(\\.isWhitespace)", "true"),
    Mutant("quantitiesignored", D, "Self.quantities(in: words) == Self.quantities(in: template)", "true"),
    Mutant("quantitiesunordered", D, "Self.quantities(in: words) == Self.quantities(in: template)", "Set(Self.quantities(in: words)) == Set(Self.quantities(in: template))"),
    Mutant("markersignored", D, "Self.markers(in: words) == Self.markers(in: template)", "true"),
    Mutant("markersuncounted", D, "Self.markers(in: words) == Self.markers(in: template)", "Set(Self.markers(in: words).keys) == Set(Self.markers(in: template).keys)"),
    Mutant("claimsignored", D, "claims.isEmpty", "true"),
    Mutant("templateclaimsrefused", D, "Self.claims(in: words).subtracting(Self.claims(in: template))", "Self.claims(in: words)"),
    Mutant("decimalssplit", D, r"/(?:\b(?<month>\p{L}+)\.?\s+)?(?<number>\d+(?:[.,]\d+)*)(?:\s*(?<unit>°?\p{L}+(?:\/\p{L}+)?|%))?/", r"/(?:\b(?<month>\p{L}+)\.?\s+)?(?<number>\d+)(?:\s*(?<unit>°?\p{L}+(?:\/\p{L}+)?|%))?/"),
    Mutant("unitdropped", D, 'match.output.unit.map { "\\(number) \\($0)" } ?? number', "number"),
    Mutant("monthdropped", D, '"\\(month) \\(number)"', "number"),
    Mutant("anywordamonth", D, "monthNames.contains(month)", "true"),
    Mutant("unitsnotmarkers", D, "monthNames.contains($0) || unitSymbols.contains($0)", "monthNames.contains($0)"),
    Mutant("monthsnotmarkers", D, "monthNames.contains($0) || unitSymbols.contains($0)", "unitSymbols.contains($0)"),
    Mutant("claimscasesensitive", D, "text.lowercased()", "text"),
    Mutant("wordsplitonspace", D, "!character.isLetter", "character == \" \""),
    # The writer: the model only when available, its words only when they stand, the template on
    # every failure, cancellation included.
    Mutant("availabilityignored", W, "model.isAvailable", "true"),
    Mutant("wordsunchecked", W, "draft.accepts(words)", "true"),
    Mutant("cancellationkeptnothing", W, "return draft.template", 'return ""', mode="stmt", nth=2),
    Mutant("failurekeptnothing", W, "return draft.template", 'return ""', mode="stmt", nth=3),
    Mutant("instructionsdropped", W, "Self.instructions", '""'),
    Mutant("promptwithoutfacts", W, 'draft.facts.map { "- \\($0)" }.joined(separator: "\\n")', '""'),
]
