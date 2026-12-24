# Planted bugs for CalloutPlacementModule; run with `just mutate CalloutPlacementModule`. See
# scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/CalloutPlacementModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole
# statements rather than an expression. Every mutant must be caught; one that survives needs a test,
# or a note here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# CalloutPlacementModule.pins.json beside this file names the tests that caught each mutant;
# `just mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run
# under a mutant before it counts as caught (120 by default).

TESTS = ["CalloutPlacementModuleTests"]

C = "CalloutPlacement.swift"

MUTANTS = [
    # The share of the plot.
    Mutant("halfplot", C, "static let plotShare: CGFloat = 0.6", "static let plotShare: CGFloat = 0.5"),
    # Which side.
    Mutant("middletrailing", C, ">= middle ? .leading : .trailing", "> middle ? .leading : .trailing"),
    Mutant("sidesswapped", C, ">= middle ? .leading : .trailing", ">= middle ? .trailing : .leading"),
    Mutant("unknowntrailing", C, "?? .leading", "?? .trailing", nth=0),
    Mutant("selectionunclamped", C, "min(max($0, plot.lowerBound), plot.upperBound)", "$0"),
    Mutant("middleisleading", C, "(plot.lowerBound + plot.upperBound) / 2", "plot.lowerBound"),
    # The width.
    Mutant("widthignoresmax", C, "max(min(maxWidth, plotWidth * plotShare), 0)", "max(plotWidth * plotShare, 0)"),
    Mutant("widthignoresplot", C, "max(min(maxWidth, plotWidth * plotShare), 0)", "max(maxWidth, 0)"),
    Mutant("widthnegative", C, "max(min(maxWidth, plotWidth * plotShare), 0)", "min(maxWidth, plotWidth * plotShare)"),
    Mutant("compactatmax", C, "width(plotWidth: plotWidth, maxWidth: maxWidth) < maxWidth", "width(plotWidth: plotWidth, maxWidth: maxWidth) <= maxWidth"),
    # The leading edge.
    Mutant("trailingflush", C, "case .trailing: plot.upperBound - width", "case .trailing: plot.upperBound"),
    Mutant("leadingatupper", C, "case .leading: plot.lowerBound", "case .leading: plot.upperBound - width"),
    # Spanning the plot.
    # Whole expressions, as an expr mutant's text must be. The spanning placement's width is the
    # third `plot.upperBound - plot.lowerBound` once spanningtrailing has written its own copy: the
    # first is the width's in init, the second spanningtrailing's mutant.
    Mutant("spanningtrailing", C, "CalloutPlacement(side: .leading, width: plot.upperBound - plot.lowerBound, plot: plot)", "CalloutPlacement(side: .trailing, width: plot.upperBound - plot.lowerBound, plot: plot)"),
    Mutant("spanningshare", C, "plot.upperBound - plot.lowerBound", "(plot.upperBound - plot.lowerBound) * plotShare", nth=2),
]
