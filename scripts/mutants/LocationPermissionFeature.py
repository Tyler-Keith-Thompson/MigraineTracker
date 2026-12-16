# Planted bugs for LocationPermissionFeature; run with `just mutate LocationPermissionFeature`. See
# scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/LocationPermissionFeature/<file> (or `nth=` picks one), and mode="stmt" replaces whole
# statements rather than an expression. Every mutant must be caught; one that survives needs a
# test, or a note here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: the checks of Task.isCancelled after the request, which matter only once the screen
# has gone away, where no test can read whether onFinish ran; and the logging.
#
# LocationPermissionFeature.pins.json beside this file names the tests that caught each mutant;
# `just mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may
# run under a mutant before it counts as caught (120 by default).

TESTS = ["LocationPermissionFeatureTests"]

V = "LocationPermissionView.swift"

MUTANTS = [
    Mutant("allownotasking", V, "state = .asking", "", mode="stmt"),
    # The "Not now" button's onFinish() comes first, the one after the request second.
    Mutant("notnowsilent", V, "onFinish()", "", mode="stmt", nth=0),
    Mutant("allownotfinishing", V, "onFinish()", "", mode="stmt", nth=1),
    # The disabled modifier's comparison comes first, the request's guard second.
    Mutant("enabledwhileasking", V, "state == .asking", "false", nth=0),
    Mutant("askswithoutallow", V, "state == .asking", "true", nth=1),
]
