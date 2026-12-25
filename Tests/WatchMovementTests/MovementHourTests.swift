import Foundation
import Testing
import WatchMovement

@Suite
struct MovementHourTests {
    // 1970-01-01 01:00:00 is 3,600: a whole hour is its own start, the last moment of an hour is in it,
    // and a time before 1970 falls in the hour that began before it.
    @Test(arguments: [(3_600.0, 3_600.0), (7_199.75, 3_600), (7_200, 7_200), (-1, -3_600)])
    func anHourStartsAtTheWholeHourOfUTCItsTimeFallsIn(time: Double, start: Double) {
        let expected = Date(timeIntervalSince1970: start)

        let actual = MovementHour.start(holding: Date(timeIntervalSince1970: time))

        #expect(actual == expected)
    }
}
