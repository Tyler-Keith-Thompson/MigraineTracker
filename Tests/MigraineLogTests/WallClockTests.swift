import DependencyInjection
import Foundation
import MigraineLog
import Testing

// The production clock reads the phone's own; it can only be pinned between two readings of the
// system's date taken around it.
struct WallClockTests {
    @Test func theMigraineLogClockReadsThePhonesTimeNow() {
        withTestContainer {
            Container.migraineLogClock.useProduction()
            let sut = Container.migraineLogClock()
            let earliest = Date()

            let actual = sut.now

            let latest = Date()
            #expect(actual >= earliest)
            #expect(actual <= latest)
        }
    }

    @Test func theMigraineLogClockMovesOnBetweenReadings() {
        withTestContainer {
            Container.migraineLogClock.useProduction()
            let sut = Container.migraineLogClock()
            let first = sut.now
            let between = Date()

            let actual = sut.now

            #expect(first <= between)
            #expect(actual >= between)
        }
    }
}
