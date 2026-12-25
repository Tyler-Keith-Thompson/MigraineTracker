# Planted bugs for WatchMovement; run with `just mutate WatchMovement`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/WatchMovement/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the hours waiting cleared once written, in keep(). Kept, they lose to the equal ones
# written in every read and every later keep.
#
# Not planted: the still threshold's own edge (`<` for `<=`). A deviation of exactly 13 thousandths
# is a matter of rounding.
#
# Not planted: _MovementSensor's Core Motion code, which no test reaches: the simulator records no
# accelerometer.
#
# Not planted: the file written atomically and with complete-until-first-unlock protection. Neither
# shows on the Mac, where the tests run: no write is cut short, and the protection classes are iOS's.
#
# Not planted: the count that spares a read with nothing expired its write in hours(in:now:). A write
# of the same hours leaves what is read as it was; it only costs time.
#
# Not planted: the per-identifier key cache in loaded(). Without it each hour asks the key store
# again and gets the same key, so what is read is the same; it only saves Keychain reads.
#
# WatchMovement.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["WatchMovementTests"]

H = "MovementHour.swift"
A = "MovementAccumulator.swift"
S = "SealedMovementHours.swift"
O = "SealedMovementHour.swift"
K = "MovementHourKeys.swift"
F = "MovementHourStorage.swift"
T = "MovementHourStore.swift"

MUTANTS = [
    # The whole hour a time falls in, before 1970 too.
    Mutant("hourtowardzero", H, "(date.timeIntervalSince1970 / duration).rounded(.down)", "(date.timeIntervalSince1970 / duration).rounded(.towardZero)"),
    # The hour's figures.
    Mutant("oneaxisdropped", A, "xAxis * xAxis + yAxis * yAxis + zAxis * zAxis", "xAxis * xAxis + yAxis * yAxis"),
    Mutant("belowgravitycounts", A, "max(size - 1, 0)", "(size - 1)"),
    Mutant("gravitycounts", A, "max(size - 1, 0)", "size"),
    Mutant("notfinitecounted", A, "size.isFinite", "true"),
    Mutant("beforethehourcounted", A, "offset >= 0", "offset > -1"),
    Mutant("hoursendcounted", A, "offset < MovementHour.duration", "offset < MovementHour.duration - 1"),
    Mutant("ingravities", A, "movement / Double(sampleCount) * 1_000", "movement / Double(sampleCount)"),
    Mutant("lowerthreshold", A, "0.013", "0.011"),
    Mutant("higherthreshold", A, "0.013", "0.015"),
    Mutant("emptyminutesstill", A, "minutes.filter { $0.count > 0 }", "minutes"),
    Mutant("alwaysworn", A, "still < recorded.count", "true"),
    Mutant("wornwhenallmove", A, "still < recorded.count", "still == 0"),
    Mutant("samplesnotseconds", A, "recordedSeconds.count { $0 }", "sampleCount"),
    Mutant("spreadnotrunning", A, "squaredDistance += distance * (size - mean)", "squaredDistance += distance * distance", mode="stmt"),
    Mutant("onehourminute", A, "minutes[second / 60].add(size)", "minutes[0].add(size)", mode="stmt"),
    # What is kept: 400 days, one of each hour, the one with more recorded.
    Mutant("agestrict", S, "now.timeIntervalSince(hour.hour.start) <= retention", "now.timeIntervalSince(hour.hour.start) < retention"),
    Mutant("shorterage", S, "400 * 24 * 60 * 60", "399 * 24 * 60 * 60"),
    Mutant("noprune", S, "updated = updated.filter { Self.isKept($0.value.received, at: now) }", "", mode="stmt"),
    Mutant("tielater", S, "hour.recordedSeconds > other.hour.recordedSeconds", "hour.recordedSeconds >= other.hour.recordedSeconds"),
    Mutant("lesserstands", S, "hour.recordedSeconds > other.hour.recordedSeconds", "hour.recordedSeconds < other.hour.recordedSeconds"),
    # A read never gives an expired hour, writes the rest back, and tries again when it couldn't.
    Mutant("expiredread", S, "everything.filter { Self.isKept($0.value.received, at: now) }", "everything"),
    Mutant("expiredleftinfile", S, "(try? write(current)) != nil", "true"),
    Mutant("failedpruneforgotten", S, "(try? write(current)) != nil", "((try? write(current)) != nil || true)"),
    Mutant("expiredwaitingread", S, "pending = pending.filter { Self.isKept($0.value, at: now) }", "", mode="stmt"),
    # What waits for a key is read back, and written once a key is there.
    Mutant("pendingnotread", S, "current.mapValues(\\.received).merging(pending) { written, waiting in waiting.recordsMore(than: written) ? waiting : written }",
           "current.mapValues(\\.received)"),
    Mutant("nothingnewwrites", S, "!new.isEmpty", "true"),
    Mutant("unopenedfails", S, "passedOver = true\n                continue", "throw .cannotRead", mode="stmt"),
    Mutant("latestfirst", S, "$0.hour.start < $1.hour.start", "$0.hour.start > $1.hour.start"),
    Mutant("endincluded", S, "$0.hour.start < interval.end", "$0.hour.start <= interval.end"),
    Mutant("startleftout", S, "$0.hour.start >= interval.start", "$0.hour.start > interval.start"),
    # Bound to its purpose.
    Mutant("anotherslabel", O, "Data(\"MovementHour\".utf8)", "Data(\"SharedItem\".utf8)"),
    # The keys: made for the app's own records, the race read again, a lost key passed over.
    Mutant("personallogged", K, "dataKeyStore.makeDataKey(for: .background)", "dataKeyStore.makeDataKey(for: .personLogged)"),
    Mutant("racefails", K, "guard let key = try? dataKeyStore.dataKey() else { throw .dataKeyUnavailable }\n                return key",
           "throw .dataKeyUnavailable", mode="stmt"),
    # The first `return nil`, a missing key's; the last `throw .dataKeyUnavailable`, the sixth once
    # racefails and missingkeyfails have written theirs, any other failure's.
    Mutant("missingkeyfails", K, "return nil", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("lockedpassedover", K, "throw .dataKeyUnavailable", "return nil", mode="stmt", nth=5),
    # The file: out of backups, one that can't be read for now not taken for empty.
    Mutant("backedup", F, "values.isExcludedFromBackup = true", "values.isExcludedFromBackup = false"),
    Mutant("unreadableasempty", F, "throw .cannotRead", "return []", mode="stmt"),
    # The revision counts a keep once it ends, a failed one too.
    Mutant("revisionnotcounted", T, "changes.current", "0"),
]
