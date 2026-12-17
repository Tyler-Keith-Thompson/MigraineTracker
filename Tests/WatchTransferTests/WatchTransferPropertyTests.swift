// Property tests against a naive reference: any migraine travels through its user info unchanged,
// and whatever the watch's deliveries hold, in any order with any repeats and with user info that
// holds no migraine among them, the phone's log ends up with each migraine sent exactly once, as a
// set of the migraines sent would. Each test is self-contained; see MigraineReceiverTests.swift.

import Afluent
import DependencyInjection
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing
import WatchTransfer

@Suite("WatchTransfer: properties", .timeLimit(.minutes(1)))
struct WatchTransferPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Times are
    // drawn as any bits that make a finite number, so the extremes travel too.
    @Test("Any migraine travels through its user info unchanged", .tags(.randomized))
    func anyMigraineTravelsThroughItsUserInfoUnchanged() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let severities: [MigraineEntry.Severity?] = [nil, .mild, .moderate, .severe]
            func time() -> Date {
                while true {
                    let seconds = generator.bernoulli(0.5)
                        ? Double(bitPattern: generator.next())
                        : generator.uniform(in: -1e10 ..< 1e10)
                    if seconds.isFinite { return Date(timeIntervalSinceReferenceDate: seconds) }
                }
            }
            let bytes = (0 ..< 16).map { _ in UInt8(generator.integer(in: 0 ... 255)) }
            let start = time()
            let end: Date? = generator.bernoulli(0.5) ? time() : nil
            let expected = MigraineEntry(
                id: UUID(uuid: (
                    bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                    bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
                )),
                start: start,
                end: end,
                severity: severities[generator.integer(in: 0 ... 3)]
            )

            let actual = try? MigraineEntry(userInfo: expected.userInfo)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // A few migraines, some sharing a start, delivered up to 30 times in a drawn order with repeats,
    // and user info that holds none mixed in. Same seeding as above.
    @Test("Any deliveries with repeats log each migraine once", .tags(.randomized))
    func anyDeliveriesWithRepeatsLogEachMigraineOnce() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let starts = (0 ..< 3).map { _ in Date(timeIntervalSince1970: generator.uniform(in: 0 ..< 7_200)) }
            let entries = (0 ..< generator.integer(in: 0 ... 6)).map { _ in
                MigraineEntry(start: starts[generator.integer(in: 0 ... 2)])
            }
            let deliveries: [[String: Data]] = (0 ..< generator.integer(in: 0 ... 30)).compactMap { _ in
                if generator.bernoulli(0.1) { return [:] }
                return entries.isEmpty ? nil : entries[generator.integer(in: 0 ..< entries.count)].userInfo
            }
            let expected = Set(entries.filter { entry in deliveries.contains(entry.userInfo) })

            await withTestContainer {
                Container.migraineReceiver.useProduction()
                Container.migraineLogStore.useProduction()
                Container.receivedMigraineIDs.useProduction()
                let (received, delivery) = AsyncStream<[String: Data]>.makeStream()
                for userInfo in deliveries {
                    delivery.yield(userInfo)
                }
                delivery.finish()
                let session = MockWatchSession()
                given(session).activate().willReturn()
                given(session).receivedUserInfo.willReturn(received)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }

                let sut = Container.migraineReceiver()
                await sut.run()
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                let actual = (try? await Container.migraineLogStore().entries(in: everything).execute()) ?? []

                #expect(Set(actual) == expected, "seed \(seed)")
                #expect(actual.count == expected.count, "seed \(seed)")
                for entry in expected {
                    verify(session).transferUserInfo(.value(MigraineReceipt(id: entry.id).userInfo))
                        .called(.exactly(deliveries.count { $0 == entry.userInfo }))
                }
            }
        }
    }

    // Same seeding as above.
    @Test("Any identifier travels through its receipt unchanged", .tags(.randomized))
    func anyIdentifierTravelsThroughItsReceiptUnchanged() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let bytes = (0 ..< 16).map { _ in UInt8(generator.integer(in: 0 ... 255)) }
            let expected = MigraineReceipt(id: UUID(uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            )))

            let actual = try? MigraineReceipt(userInfo: expected.userInfo)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Inserts and lookups drawn from a few identifiers, so repeats are common, against a Set, in a
    // file read back afresh at the end. Same seeding as above.
    @Test("The received identifiers answer as a set of those inserted would", .tags(.randomized))
    func theReceivedIdentifiersAnswerAsASetOfThoseInsertedWould() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let ids = (0 ..< 4).map { index in UUID(uuid: (UInt8(index), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) }
            let steps = (0 ..< generator.integer(in: 0 ... 20)).map { _ in
                (insert: generator.bernoulli(0.5), id: ids[generator.integer(in: 0 ..< ids.count)])
            }
            let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
            let url = directory.appending(path: "ReceivedMigraineIDs")
            defer { try? FileManager.default.removeItem(at: directory) }
            var reference: Set<UUID> = []
            var expected: [Bool?] = []
            for step in steps {
                if step.insert {
                    reference.insert(step.id)
                } else {
                    expected.append(reference.contains(step.id))
                }
            }
            let expectedAfter: [Bool?] = ids.map { reference.contains($0) }

            await withTestContainer {
                Container.receivedMigraineIDsFile.useProduction()
                let sut = Container.receivedMigraineIDsFile(url)
                var actual: [Bool?] = []
                for step in steps {
                    if step.insert {
                        try? await sut.insert(step.id).execute()
                    } else {
                        actual.append(try? await sut.contains(step.id).execute())
                    }
                }
                #expect(actual == expected, "seed \(seed)")
            }
            await withTestContainer {
                Container.receivedMigraineIDsFile.useProduction()
                let reread = Container.receivedMigraineIDsFile(url)
                var actualAfter: [Bool?] = []
                for id in ids {
                    actualAfter.append(try? await reread.contains(id).execute())
                }
                #expect(actualAfter == expectedAfter, "seed \(seed)")
            }
        }
    }
}
