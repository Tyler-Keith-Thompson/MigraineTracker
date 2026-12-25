import Foundation
import Testing
@testable import WatchMovement

// Hand-worked hours. A size is the length of the acceleration (x, y, z) in gravities; the movement is
// the mean of how far it stands above 1, in thousandths. Times are seconds into the hour that starts
// 2026-12-16 00:00 UTC.
@Suite
struct MovementAccumulatorTests {
    @Test func anHourWithNoSampleIsNone() {
        let sut = MovementAccumulator(hourStarting: Date(timeIntervalSince1970: 1_797_379_200))

        let actual = sut.hour

        #expect(actual == nil)
    }

    // One size varies by nothing, so its minute is still and the watch looks unworn.
    @Test func oneSampleIsOneSecondOfAStillMinuteWithTheWatchUnworn() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHour(start: start, recordedSeconds: 1, meanMovement: 500, stillMinutes: 1, isWorn: false)

        var sut = MovementAccumulator(hourStarting: start)
        sut.add(x: 1.5, y: 0, z: 0, at: start)
        let actual = sut.hour

        #expect(actual == expected)
    }

    // (2, 3, 6) is 7 long, 6 above gravity; (0.5, 0, 0) is below it, so it counts as none, not as less
    // than none. The mean of 6 and 0 is 3, in thousandths 3,000.
    @Test func theMovementIsTheMeanOfHowFarTheSizeStandsAboveGravityAndNeverBelowNone() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHour(start: start, recordedSeconds: 2, meanMovement: 3_000, stillMinutes: 0, isWorn: true)

        var sut = MovementAccumulator(hourStarting: start)
        sut.add(x: 2, y: -3, z: 6, at: start)
        sut.add(x: 0.5, y: 0, z: 0, at: start.addingTimeInterval(1))
        let actual = sut.hour

        #expect(actual == expected)
    }

    // Sizes a distance d either side of 1, as many each way, have a standard deviation of d: 12
    // thousandths is still and 14 isn't.
    @Test(arguments: [(0.012, 1, false), (0.014, 0, true)])
    func aMinuteIsStillWhenItsSizeVariesByUnderThirteenThousandths(distance: Double, stillMinutes: Int, isWorn: Bool) {
        let start = Date(timeIntervalSince1970: 1_797_379_200)

        var sut = MovementAccumulator(hourStarting: start)
        for second in 0 ..< 60 {
            sut.add(x: 0, y: 0, z: second.isMultiple(of: 2) ? 1 + distance : 1 - distance, at: start.addingTimeInterval(Double(second)))
        }
        let actual = sut.hour

        #expect(actual?.stillMinutes == stillMinutes)
        #expect(actual?.isWorn == isWorn)
        #expect(actual?.recordedSeconds == 60)
    }

    // 1 g through second 59.99 and 1.5 g from second 60: within each minute nothing varies, where one
    // minute holding both would.
    @Test func aSampleAtAMinutesEndBelongsToTheNext() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHour(start: start, recordedSeconds: 2, meanMovement: 250, stillMinutes: 2, isWorn: false)

        var sut = MovementAccumulator(hourStarting: start)
        sut.add(x: 0, y: 0, z: 1, at: start.addingTimeInterval(59.99))
        sut.add(x: 0, y: 0, z: 1.5, at: start.addingTimeInterval(60))
        let actual = sut.hour

        #expect(actual == expected)
    }

    @Test func aSampleBeforeTheHourOrAtItsEndIsPassedOver() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHour(start: start, recordedSeconds: 2, meanMovement: 1_000, stillMinutes: 2, isWorn: false)

        var sut = MovementAccumulator(hourStarting: start)
        sut.add(x: 9, y: 0, z: 0, at: start.addingTimeInterval(-0.25))
        sut.add(x: 2, y: 0, z: 0, at: start)
        sut.add(x: 2, y: 0, z: 0, at: start.addingTimeInterval(3_599.75))
        sut.add(x: 9, y: 0, z: 0, at: start.addingTimeInterval(3_600))
        let actual = sut.hour

        #expect(actual == expected)
    }

    // The last is finite on each axis, but its size overflows.
    @Test(arguments: [(Double.nan, 0.0, 0.0), (0, .infinity, 0), (0, 0, -.infinity), (1e200, 1e200, 1e200)])
    func aSampleWhoseSizeIsntFiniteIsPassedOver(east: Double, north: Double, up: Double) {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHour(start: start, recordedSeconds: 1, meanMovement: 1_000, stillMinutes: 1, isWorn: false)

        var sut = MovementAccumulator(hourStarting: start)
        sut.add(x: 0, y: 2, z: 0, at: start)
        sut.add(x: east, y: north, z: up, at: start.addingTimeInterval(1))
        let actual = sut.hour

        #expect(actual == expected)
    }

    // A watch on its charger: every second recorded, none of its 60 minutes varying.
    @Test func aWholeHourWithoutMovementLooksUnworn() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHour(start: start, recordedSeconds: 3_600, meanMovement: 0, stillMinutes: 60, isWorn: false)

        var sut = MovementAccumulator(hourStarting: start)
        for second in 0 ..< 3_600 {
            sut.add(x: 0, y: 0, z: 1, at: start.addingTimeInterval(Double(second)))
        }
        let actual = sut.hour

        #expect(actual == expected)
    }

    // Two samples a second, all of the last minute's odd ones at 3 g: 120 of 7,200 samples, 60 of them
    // 2 above gravity, so 2,000 * 60 / 7,200.
    @Test func oneMinuteOfMovementMakesTheHourWornAndTheOthersStill() throws {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expectedMovement = 2_000.0 * 60 / 7_200

        var sut = MovementAccumulator(hourStarting: start)
        for sample in 0 ..< 7_200 {
            sut.add(x: 0, y: 0, z: sample >= 7_080 && !sample.isMultiple(of: 2) ? 3 : 1, at: start.addingTimeInterval(Double(sample) / 2))
        }
        let actual = try #require(sut.hour)

        #expect(actual.recordedSeconds == 3_600)
        #expect(actual.stillMinutes == 59)
        #expect(actual.isWorn)
        #expect(abs(actual.meanMovement - expectedMovement) < 1e-9)
    }
}
