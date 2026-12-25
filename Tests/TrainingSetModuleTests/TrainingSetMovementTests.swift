import BarometerService
import Foundation
import PressureHistory
import Testing
import TrainingSetModule
import WatchMovement

// The watch's movement beside one weather reading at the example's hour, H, 2026-12-16 12:00 UTC. The
// day before it starts at H - 24 through H - 1, and the day that one is compared with at H - 48 through
// H - 25. Unless a test says otherwise, each hour arrived at H.
@Suite("TrainingSetModule: movement")
struct TrainingSetMovementTests {
    // The day before: 10, 20 and 60 mg over 3,600, 3,600 and 1,800 seconds, (36,000 + 72,000 + 108,000) /
    // 9,000 = 24; 15, 45 and 15 minutes still, 75 of 150. The same clock hours a day earlier: 30, 40 and 20
    // mg, so -20, -20 and 40 more, each pair weighing by its shorter side: (-72,000 - 72,000 + 72,000) /
    // 9,000 = -8. Still, 0.25, 0.75 and 0.5 against 0.25, 0.5 and 0.25: (0 + 900 + 450) / 9,000 = 0.15.
    @Test func theMovementIsTheDayBeforeWeighedByItsTimeAndItsChangeThatOfTheSameClockHours() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        func movement(_ hours: Int, _ seconds: Int, _ mean: Double, still: Int) -> ReceivedMovementHour {
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(hours) * 3_600), recordedSeconds: seconds, meanMovement: mean, stillMinutes: still,
                    isWorn: true
                ),
                receivedAt: hour
            )
        }
        let hours = [
            movement(-1, 1_800, 60, still: 15), movement(-24, 3_600, 10, still: 15), movement(-2, 3_600, 20, still: 45),
            movement(-48, 3_600, 30, still: 15), movement(-26, 3_600, 40, still: 30), movement(-25, 3_600, 20, still: 15)
        ]
        let expected = TrainingExample.MovementFeatures(movement: 24, stillShare: 0.5, movementChange: -8, stillShareChange: 0.15)

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual == expected)
    }

    // Ended before H, but sent only when the watch app was next opened, half an hour after H: at H no
    // prediction could have read them. At H + 1 they had arrived, so that hour's example does.
    @Test func hoursThatArrivedAfterTheExamplesHourGiveItNothingAndALaterExampleTheirMovement() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = [0.0, 3_600].map { offset in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour.addingTimeInterval(offset), source: .weather
            ))
        }
        let hours = [-3, -2, -1, -27, -26, -25].map { offset in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(offset) * 3_600), recordedSeconds: 3_600, meanMovement: offset > -24 ? 30 : 20,
                    stillMinutes: 30, isWorn: true
                ),
                receivedAt: hour.addingTimeInterval(1_800)
            )
        }
        let expected = [
            TrainingExample.MovementFeatures(),
            TrainingExample.MovementFeatures(movement: 30, stillShare: 0.5, movementChange: 10, stillShareChange: 0)
        ]

        let sut = try TrainingSet(entries: weather, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(3_601), movement: hours)
        let actual = sut.examples.map(\.features.movement)

        #expect(actual == expected)
    }

    // Whether there are three hours, and three pairs, turns on when one hour arrived: just at H counts, a
    // second later doesn't. An hour of the day before's that is late leaves the levels and takes the changes.
    @Test(arguments: [(-1, 0.0, true, true), (-1, 1, false, false), (-25, 0, true, true), (-25, 1, true, false)])
    func anHourThatArrivedJustAtTheExamplesHourCounts(late: Int, secondsAfter: Double, hasLevels: Bool, hasChanges: Bool) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        let hours = [-3, -2, -1, -27, -26, -25].map { offset in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(offset) * 3_600), recordedSeconds: 3_600, meanMovement: 20, stillMinutes: 30, isWorn: true
                ),
                receivedAt: offset == late ? hour.addingTimeInterval(secondsAfter) : hour.addingTimeInterval(-600)
            )
        }
        let expected = TrainingExample.MovementFeatures(
            movement: hasLevels ? 20 : nil,
            stillShare: hasLevels ? 0.5 : nil,
            movementChange: hasChanges ? 0 : nil,
            stillShareChange: hasChanges ? 0 : nil
        )

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual == expected)
    }

    // Two hours aren't enough for the levels, nor two pairs for the changes, though the levels then have
    // their three.
    @Test(arguments: [(2, 2, false, false), (3, 2, true, false), (3, 3, true, true)])
    func theLevelsNeedThreeHoursAndTheChangesThreePairs(now: Int, dayBefore: Int, hasLevels: Bool, hasChanges: Bool) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        let hours = ((1 ... now).map { -$0 } + (1 ... dayBefore).map { -24 - $0 }).map { offset in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(offset) * 3_600), recordedSeconds: 60, meanMovement: 20, stillMinutes: 0, isWorn: true
                ),
                receivedAt: hour
            )
        }
        let expected = TrainingExample.MovementFeatures(
            movement: hasLevels ? 20 : nil,
            stillShare: hasLevels ? 0 : nil,
            movementChange: hasChanges ? 0 : nil,
            stillShareChange: hasChanges ? 0 : nil
        )

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual == expected)
    }

    // Three hours of the day at 50 mg and three of the night at 2, and the day before only the night's, at 2
    // as well: the person moved no more than then, though the two days' means differ by 24.
    @Test func theChangeComparesOnlyTheClockHoursHeldOnBothDays() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        let hours = [(-1, 50.0), (-2, 50), (-3, 50), (-10, 2), (-11, 2), (-12, 2), (-34, 2), (-35, 2), (-36, 2)].map { offset, mean in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(offset) * 3_600), recordedSeconds: 3_600, meanMovement: mean,
                    stillMinutes: mean == 2 ? 60 : 0, isWorn: true
                ),
                receivedAt: hour
            )
        }
        let expected = TrainingExample.MovementFeatures(movement: 26, stillShare: 0.5, movementChange: 0, stillShareChange: 0)

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual == expected)
    }

    // The hour H starts is still to come at H, whatever its arrival says (the iPhone's clock was set back
    // since), and H - 49 is before both days: whatever they hold changes nothing. H - 25 is the day
    // before's alone, so it is no level.
    @Test func noHourThatEndsAfterTheExamplesOrStartsBeforeTheTwoDaysCounts() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        func movement(_ hours: Int, _ mean: Double) -> ReceivedMovementHour {
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(hours) * 3_600), recordedSeconds: 3_600, meanMovement: mean, stillMinutes: 0, isWorn: true
                ),
                receivedAt: hour.addingTimeInterval(-60)
            )
        }
        let within = [-24, -12, -1, -48, -36, -25].map { movement($0, 20) }
        let outside = [-50, -49, 0, 1].map { movement($0, 900) }
        let expected = TrainingExample.MovementFeatures(movement: 20, stillShare: 0, movementChange: 0, stillShareChange: 0)

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: within + outside)
        let withoutTheDay = try TrainingSet(
            entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: Array(within[1...]) + outside
        )
        let actual = try #require(sut.examples.first).features.movement
        let actualWithoutTheDay = try #require(withoutTheDay.examples.first).features.movement

        #expect(actual == expected)
        #expect(actualWithoutTheDay == TrainingExample.MovementFeatures())
    }

    // Both days recorded, but the watch lay on its charger on one of them: a level needs its own hours
    // and a change both.
    @Test(arguments: [true, false])
    func hoursTheWatchWasntWornGiveNothingAndAChangeNeedsBothDays(wornNow: Bool) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        let hours = [-3, -2, -1, -27, -26, -25].map { offset in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(offset) * 3_600), recordedSeconds: 3_600, meanMovement: 20, stillMinutes: 30,
                    isWorn: (offset > -24) == wornNow
                ),
                receivedAt: hour
            )
        }
        let expected = TrainingExample.MovementFeatures(movement: wornNow ? 20 : nil, stillShare: wornNow ? 0.5 : nil)

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual == expected)
    }

    // One recording of the hour before it, whole, stands over a shorter one, in either order, and from when
    // it arrived itself: where that is after H, the shorter one's arrival doesn't stand in for it.
    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func ofTwoOfTheSameHourTheOneWithMoreRecordedCountsFromItsOwnArrival(longerFirst: Bool, longerInTime: Bool) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        func movement(_ hours: Int, _ seconds: Int, _ mean: Double, inTime: Bool) -> ReceivedMovementHour {
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(hours) * 3_600), recordedSeconds: seconds, meanMovement: mean, stillMinutes: 0, isWorn: true
                ),
                receivedAt: hour.addingTimeInterval(inTime ? 0 : 60)
            )
        }
        let longer = movement(-1, 3_600, 20, inTime: longerInTime)
        let shorter = movement(-1, 60, 900, inTime: true)
        let before = [movement(-2, 3_600, 20, inTime: true), movement(-3, 3_600, 20, inTime: true)]
        let expected: Double? = longerInTime ? 20 : nil

        let sut = try TrainingSet(
            entries: [weather],
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            movement: before + (longerFirst ? [longer, shorter] : [shorter, longer])
        )
        let actual = try #require(sut.examples.first).features.movement.movement

        #expect(actual == expected)
    }

    // A recording that began ten seconds before a minute's end has a still minute of 10 seconds: 151 still
    // minutes are 9,060 seconds, over the 9,010 recorded a share past 1. Against a day before never still,
    // the change is 1 too, the last pair's own 1,860 seconds over 1,810 held to it.
    @Test func theStillShareNeverPassesOne() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        let hours = [
            (-1, 3_600, 60), (-2, 3_600, 60), (-3, 1_810, 31), (-25, 3_600, 0), (-26, 3_600, 0), (-27, 3_600, 0)
        ].map { offset, seconds, still in
            ReceivedMovementHour(
                hour: MovementHour(
                    start: hour.addingTimeInterval(Double(offset) * 3_600), recordedSeconds: seconds, meanMovement: 1, stillMinutes: still,
                    isWorn: true
                ),
                receivedAt: hour
            )
        }

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual.stillShare == 1)
        #expect(actual.stillShareChange == 1)
    }

    // Figures no hour can have: a movement that isn't a number or is below 0, seconds of 0 or past an
    // hour's, still minutes past its 60 or below 0, and a start off the whole hour.
    @Test(arguments: [
        (0.0, 3_600, Double.nan, 0), (0, 3_600, .infinity, 0), (0, 3_600, -1, 0), (0, 0, 20, 0), (0, 3_601, 20, 0),
        (0, 3_600, 20, 61), (0, 3_600, 20, -1), (0.5, 3_600, 20, 0), (.nan, 3_600, 20, 0)
    ])
    func aDamagedHourCountsForNothing(offset: Double, seconds: Int, mean: Double, still: Int) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather
        ))
        let damaged = MovementHour(
            start: hour.addingTimeInterval(-3_600 + offset), recordedSeconds: seconds, meanMovement: mean, stillMinutes: still, isWorn: true
        )
        let whole = (2 ... 4).map { hours in
            MovementHour(
                start: hour.addingTimeInterval(Double(-hours) * 3_600), recordedSeconds: 3_600, meanMovement: 24, stillMinutes: 6, isWorn: true
            )
        }
        let hours = ([damaged] + whole).map { ReceivedMovementHour(hour: $0, receivedAt: hour) }
        let expected = TrainingExample.MovementFeatures(movement: 24, stillShare: 0.1)

        let sut = try TrainingSet(entries: [weather], migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), movement: hours)
        let actual = try #require(sut.examples.first).features.movement

        #expect(actual == expected)
    }

    // The look-back is the two days compared: its first hour, H - 48, counts.
    @Test func theLookBackReachesTheFirstHourTheChangeReads() {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)

        let actual = hour.addingTimeInterval(-TrainingSet.movementLookBack)

        #expect(actual == hour.addingTimeInterval(-48 * 3_600))
    }
}
