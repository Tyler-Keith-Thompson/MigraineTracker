# Planted bugs for CalloutPlacementModule; run with `just mutate CalloutPlacementModule`. See
# scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/CalloutPlacementModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole
# statements rather than an expression. Every mutant must be caught; one that survives needs a test,
# or a note here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): selectionunclamped. The middle lies inside
# the plot, so a selection past either end is on the same side of it clamped or not; the clamp
# keeps the rule the callout is measured from on the plot, which the view draws.
#
# CalloutPlacementModule.pins.json beside this file names the tests that caught each mutant;
# `just mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run
# under a mutant before it counts as caught (120 by default).

TESTS = ["CalloutPlacementModuleTests"]

C = "CalloutPlacement.swift"

# The side of a selection, and the placement's side with or without one.
SIDE = "min(max($0, plot.lowerBound), plot.upperBound) >= middle ? .leading : .trailing"
SIDE_OF_SELECTION = "selection.map { " + SIDE + " } ?? .leading"
SIDE_OF_SELECTION_OR_TRAILING = "selection.map { min(max($0, plot.lowerBound), plot.upperBound) >= middle ? Side.leading : Side.trailing } ?? Side.trailing"

MUTANTS = [
    # Whole expressions, as an expr mutant's text must be: a declaration, a case label or an operator
    # with half its operands takes neither switch. Mutants of one file apply in this order, each
    # `nth` counting the occurrences left by those before it.
    # The leading edge (the fifth `plot.lowerBound`, the leading case's).
    Mutant("trailingflush", C, "plot.upperBound - width", "plot.upperBound"),
    Mutant("leadingatupper", C, "plot.lowerBound", "plot.upperBound - width", nth=4),
    # The share of the plot (the second 0.6; the first is a comment's).
    Mutant("halfplot", C, "0.6", "0.5", nth=1),
    # Which side: no selection, then the selection's side, each new text naming Side so the
    # expression's type is known.
    Mutant("unknowntrailing", C, SIDE_OF_SELECTION, SIDE_OF_SELECTION_OR_TRAILING),
    Mutant("middletrailing", C, SIDE, "min(max($0, plot.lowerBound), plot.upperBound) > middle ? Side.leading : Side.trailing"),
    Mutant("sidesswapped", C, SIDE, "min(max($0, plot.lowerBound), plot.upperBound) >= middle ? Side.trailing : Side.leading"),
    Mutant("selectionunclamped", C, SIDE, "$0 >= middle ? Side.leading : Side.trailing"),
    Mutant("middleisleading", C, "(plot.lowerBound + plot.upperBound) / 2", "plot.lowerBound"),
    # The width.
    Mutant("widthignoresmax", C, "max(min(maxWidth, plotWidth * plotShare), 0)", "max(plotWidth * plotShare, 0)"),
    Mutant("widthignoresplot", C, "max(min(maxWidth, plotWidth * plotShare), 0)", "max(maxWidth, 0)"),
    Mutant("widthnegative", C, "max(min(maxWidth, plotWidth * plotShare), 0)", "min(maxWidth, plotWidth * plotShare)"),
    Mutant("compactatmax", C, "width(plotWidth: plotWidth, maxWidth: maxWidth) < maxWidth", "width(plotWidth: plotWidth, maxWidth: maxWidth) <= maxWidth"),
    # Spanning the plot. The spanning placement's width is the third `plot.upperBound -
    # plot.lowerBound` once spanningtrailing has written its own copy: the first is the width's in
    # init, the second spanningtrailing's mutant.
    Mutant("spanningtrailing", C, "CalloutPlacement(side: .leading, width: plot.upperBound - plot.lowerBound, plot: plot)", "CalloutPlacement(side: .trailing, width: plot.upperBound - plot.lowerBound, plot: plot)"),
    Mutant("spanningshare", C, "plot.upperBound - plot.lowerBound", "(plot.upperBound - plot.lowerBound) * plotShare", nth=2),
]
