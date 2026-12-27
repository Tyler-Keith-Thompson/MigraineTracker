import DependencyInjection
import Foundation
import Testing
@testable import MigraineLogging

@Suite
struct PendingHealthRemovalsTests {
    @Test func theRecordInMemoryHoldsWhatIsInsertedUntilItIsRemoved() {
        let kept = UUID()
        let removed = UUID()
        let sut = _PendingHealthRemovals()
        let expected: Set = [kept]

        sut.insert(kept)
        sut.insert(kept)
        sut.insert(removed)
        sut.remove(removed)
        sut.remove(removed)

        #expect(sut.identifiers == expected)
    }

    @Test func aRecordMadeAfterARelaunchHoldsWhatTheLastOneKept() throws {
        let defaults = try #require(UserDefaults(suiteName: "PendingHealthRemovalsTests.\(UUID().uuidString)"))
        withTestContainer {
            Container.pendingHealthRemovalsDefaults.register { defaults }
            let kept = UUID()
            let removed = UUID()
            let beforeRelaunch = PendingHealthRemovalsInDefaults()
            let expected: Set = [kept]

            beforeRelaunch.insert(kept)
            beforeRelaunch.insert(removed)
            beforeRelaunch.remove(removed)
            let sut = PendingHealthRemovalsInDefaults()

            #expect(sut.identifiers == expected)
        }
    }

    @Test func aRecordWithNothingKeptIsEmpty() throws {
        let defaults = try #require(UserDefaults(suiteName: "PendingHealthRemovalsTests.\(UUID().uuidString)"))
        withTestContainer {
            Container.pendingHealthRemovalsDefaults.register { defaults }
            let sut = PendingHealthRemovalsInDefaults()

            sut.remove(UUID())

            #expect(sut.identifiers.isEmpty)
        }
    }

    @Test func aKeptValueThatIsNoIdentifierIsPassedOver() throws {
        let defaults = try #require(UserDefaults(suiteName: "PendingHealthRemovalsTests.\(UUID().uuidString)"))
        withTestContainer {
            Container.pendingHealthRemovalsDefaults.register { defaults }
            let kept = UUID()
            defaults.set(["not an identifier", kept.uuidString], forKey: PendingHealthRemovalsInDefaults.key)
            let expected: Set = [kept]

            let sut = PendingHealthRemovalsInDefaults()

            #expect(sut.identifiers == expected)
        }
    }

    // The jobs on the Health queue write it one at a time, but the app may resolve it anywhere.
    @Test func changesMadeAtOnceAreAllKept() async throws {
        let defaults = try #require(UserDefaults(suiteName: "PendingHealthRemovalsTests.\(UUID().uuidString)"))
        await withTestContainer {
            Container.pendingHealthRemovalsDefaults.register { defaults }
            let expected = Set((0 ..< 50).map { _ in UUID() })
            let sut = PendingHealthRemovalsInDefaults()

            await withTaskGroup(of: Void.self) { group in
                for identifier in expected {
                    group.addTask { sut.insert(identifier) }
                }
            }

            #expect(sut.identifiers == expected)
        }
    }
}
