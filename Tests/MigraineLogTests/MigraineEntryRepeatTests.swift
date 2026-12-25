import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

struct MigraineEntryRepeatTests {
    // The window is 7,200 seconds, its ends inside it.
    @Test(arguments: [
        (0.0, true),
        (1, true),
        (7_199, true),
        (7_200, true),
        (7_201, false),
        (86_400, false),
        (-1, true),
        (-7_200, true),
        (-7_201, false)
    ])
    func aTapForTheSameKindRepeatsAnEntryWithinTwoHoursOfItsStart(seconds: TimeInterval, expected: Bool) {
        let start = Date(timeIntervalSince1970: 1_797_349_320)
        let sut = MigraineEntry(start: start)

        let actual = sut.isProbablyRepeated(by: .migraine, at: start.addingTimeInterval(seconds))

        #expect(actual == expected)
    }

    @Test(arguments: [
        ([PainKind.migraine, .migraine], true),
        ([.migraine, .headache], false),
        ([.jointPain(.knees), .jointPain(.knees)], true),
        ([.jointPain(.knees), .jointPain(.hands)], false),
        ([.jointPain(.knees), .jointPain(nil)], false),
        ([.other(name: try PainName("sinus pain")), .other(name: try PainName("sinus pain"))], true),
        ([.other(name: try PainName("sinus pain")), .other(name: try PainName("jaw ache"))], false)
    ] as [([PainKind], Bool)])
    // The kind logged, then the one tapped for a minute after.
    func aTapForAnotherKindOrAnotherPlaceRepeatsNothing(kinds: [PainKind], expected: Bool) {
        let start = Date(timeIntervalSince1970: 1_797_349_320)
        let sut = MigraineEntry(start: start, kind: kinds[0])

        let actual = sut.isProbablyRepeated(by: kinds[1], at: start.addingTimeInterval(60))

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; see MigraineLogTriggerPropertyTests.swift. The reference
    // compares whole seconds held as integers, up to four hours either side.
    @Test("A tap repeats an entry of its kind up to 7,200 whole seconds away, whichever came first", .tags(.randomized))
    func aTapRepeatsAnEntryOfItsKindUpTo7200SecondsAway() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let kinds: [PainKind] = [.migraine, .headache, .jointPain(nil), .jointPain(.hips), .backPain]
            let logged = generator.integer(in: 0 ... kinds.count - 1)
            let tapped = generator.integer(in: 0 ... kinds.count - 1)
            let start = generator.integer(in: 0 ... 1_000_000)
            let now = start + generator.integer(in: -14_400 ... 14_400)
            let expected = logged == tapped && (start - 7_200 ... start + 7_200).contains(now)
            let sut = MigraineEntry(start: Date(timeIntervalSince1970: Double(start)), kind: kinds[logged])

            let actual = sut.isProbablyRepeated(by: kinds[tapped], at: Date(timeIntervalSince1970: Double(now)))

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
