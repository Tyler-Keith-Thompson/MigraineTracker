import DependencyInjection
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import WatchTransfer

// 1_797_346_800 is 2026-12-15T15:00Z; the repeat window is 7,200 seconds.
@Suite
struct RecentEntriesTests {
    @Test func withNothingLoggedNothingIsRepeated() {
        let sut = RecentEntries()

        let actual = sut.newestRepeat(of: .migraine, at: Date(timeIntervalSince1970: 1_797_346_800))

        #expect(actual == nil)
    }

    @Test func anEntryIsRepeatedThoughAnotherKindWasLoggedSince() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let migraine = MigraineEntry(start: now.addingTimeInterval(-600), kind: .migraine)
        let headache = MigraineEntry(start: now.addingTimeInterval(-300), kind: .headache)
        let sut = RecentEntries()

        sut.update(with: .logged(migraine), at: migraine.start)
        sut.update(with: .logged(headache), at: headache.start)
        let actual = sut.newestRepeat(of: .migraine, at: now)

        #expect(actual == migraine)
    }

    @Test func ofTwoEntriesOfAKindTheNewestIsRepeated() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let older = MigraineEntry(start: now.addingTimeInterval(-600), kind: .headache)
        let newer = MigraineEntry(start: now.addingTimeInterval(-300), kind: .headache)
        let sut = RecentEntries()

        sut.update(with: .logged(older), at: older.start)
        sut.update(with: .logged(newer), at: newer.start)
        let actual = sut.newestRepeat(of: .headache, at: now)

        #expect(actual == newer)
    }

    @Test func aRemovedEntryIsForgottenAndTheOneBeforeItIsRepeated() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let older = MigraineEntry(start: now.addingTimeInterval(-600), kind: .headache)
        let undone = MigraineEntry(start: now.addingTimeInterval(-300), kind: .headache)
        let sut = RecentEntries()

        sut.update(with: .logged(older), at: older.start)
        sut.update(with: .logged(undone), at: undone.start)
        sut.update(with: .removed(undone), at: now)
        let actual = sut.newestRepeat(of: .headache, at: now)

        #expect(actual == older)
    }

    @Test func anEntryWhoseRemovalFailedIsStillRepeated() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let entry = MigraineEntry(start: now, kind: .headache)
        let sut = RecentEntries()

        sut.update(with: .logged(entry), at: now)
        sut.update(with: .notRemoved(entry), at: now)
        let actual = sut.newestRepeat(of: .headache, at: now)

        #expect(actual == entry)
    }

    @Test func anEntryThatWasNotSavedIsNotRepeated() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let entry = MigraineEntry(start: now, kind: .headache)
        let sut = RecentEntries()

        sut.update(with: .failed(entry), at: now)
        let actual = sut.newestRepeat(of: .headache, at: now)

        #expect(actual == nil)
    }

    @Test(arguments: [(7_200.0, true), (7_201, false)])
    func anEntryIsRepeatedForTwoHours(age: TimeInterval, expected: Bool) {
        let start = Date(timeIntervalSince1970: 1_797_346_800)
        let sut = RecentEntries()

        sut.update(with: .logged(MigraineEntry(start: start, kind: .headache)), at: start)
        let actual = sut.newestRepeat(of: .headache, at: start.addingTimeInterval(age)) != nil

        #expect(actual == expected)
    }

    @Test func entriesOverTwoHoursOldAreDropped() {
        let start = Date(timeIntervalSince1970: 1_797_346_800)
        let old = MigraineEntry(start: start, kind: .migraine)
        let edge = MigraineEntry(start: start.addingTimeInterval(1), kind: .headache)
        let new = MigraineEntry(start: start.addingTimeInterval(7_201), kind: .backPain)
        let expected = [edge, new]
        let sut = RecentEntries()

        sut.update(with: .logged(old), at: old.start)
        sut.update(with: .logged(edge), at: edge.start)
        sut.update(with: .logged(new), at: new.start)
        let actual = sut.entries

        #expect(actual == expected)
    }

    @Test func painInAnotherJointIsNotARepeat() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let sut = RecentEntries()

        sut.update(with: .logged(MigraineEntry(start: now, kind: .jointPain(.knees))), at: now)
        let actual = sut.newestRepeat(of: .jointPain(.hands), at: now)

        #expect(actual == nil)
    }

    @Test func whatOneHolderOfTheRecordLogsAnotherAsksAbout() {
        withTestContainer {
            Container.recentEntries.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let entry = MigraineEntry(start: now, kind: .headache)

            Container.recentEntries().update(with: .logged(entry), at: now)
            let actual = Container.recentEntries().newestRepeat(of: .headache, at: now)

            #expect(actual == entry)
        }
    }

    // The naive reference keeps everything logged and not removed, never dropping any. Taps come up to
    // an hour apart, a second at least, so no two entries start together. propertyCheck supplies only
    // the seed; every value is drawn through SwiftPRNG, so a failure replays from the seed in its
    // message.
    @Test("Any taps ask about the newest entry of the kind within two hours", .tags(.randomized))
    func anyTapsAskAboutTheNewestEntryOfTheKindWithinTwoHours() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let kinds: [PainKind] = [.migraine, .headache, .jointPain(.knees), .jointPain(nil)]
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var now = Date(timeIntervalSince1970: 1_797_346_800)
            var held: [MigraineEntry] = []
            let sut = RecentEntries()

            for _ in 0 ..< 20 {
                now += Double(generator.integer(in: 1 ... 3_600))
                let kind = kinds[generator.integer(in: 0 ... 3)]
                let expected = held.last { $0.kind == kind && now.timeIntervalSince($0.start) <= 7_200 }

                let actual = sut.newestRepeat(of: kind, at: now)

                #expect(actual == expected, "seed \(seed)")
                let entry = MigraineEntry(start: now, kind: kind)
                sut.update(with: .logged(entry), at: now)
                if generator.bernoulli(0.25) {
                    sut.update(with: .removed(entry), at: now)
                } else {
                    held.append(entry)
                }
            }
        }
    }
}
