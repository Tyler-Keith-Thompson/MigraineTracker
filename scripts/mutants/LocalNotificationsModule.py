# Planted bugs for LocalNotificationsModule; run with `just mutate LocalNotificationsModule`. See
# scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/LocalNotificationsModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole
# statements rather than an expression. Every mutant must be caught; one that survives needs a test,
# or a note here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: _LocalNotifications, over UNUserNotificationCenter. Asking for permission shows the
# system's sheet and the answer comes from the person, so no test reaches it; its callers' tests mock
# the seam above it. The provisional request and the post run for real in WatchHomeFeatureTests'
# ProvisionalPermissionTests, which TESTS leaves out: a simulator target's mutants are never cached.
#
# LocalNotificationsModule.pins.json beside this file names the tests that caught each mutant; `just
# mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["LocalNotificationsModuleTests"]

N = "LocalNotifications.swift"

MUTANTS = [
    # What the system's answer amounts to, a provisional permission among the allowed.
    # The denied one first, as the next writes ".denied" ahead of the one it picks.
    Mutant("deniedasundecided", N, ".denied", ".undecided", nth=1),
    Mutant("undecidedasdenied", N, ".undecided", ".denied", nth=0),
    Mutant("allowedasundecided", N, ".allowed", ".undecided"),
]
