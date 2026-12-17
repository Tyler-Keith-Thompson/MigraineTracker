import Foundation
import Testing
@testable import PressureTimelineModule

// Times are UTC on Tuesday, December 15, 2026: `now` is 3:52 PM, and the charts' period, a day,
// starts at 3:52 PM the day before.
@Suite
struct BackdatedStartTests {
    @Test func aMigraineAddedAtAnHourStartsAtTheHoursStart() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let expectedStart = twoPM

        let sut = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)

        #expect(sut.start == expectedStart)
    }

    @Test func aMigraineAddedAtAMomentOfAMinuteStartsAtThatMinute() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let threeThirtyPM = Date(timeIntervalSince1970: 1_797_348_600)
        let expectedStart = threeThirtyPM

        let sut = BackdatedStart(in: DateInterval(start: threeThirtyPM, duration: 60), notBefore: now - 86_400, now: now)

        #expect(sut.start == expectedStart)
    }

    // Three hours from noon: the middle is 1:30 PM.
    @Test func aMigraineAddedAtAMomentLongerThanAnHourStartsAtItsMiddle() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let noon = Date(timeIntervalSince1970: 1_797_336_000)
        let expectedStart = Date(timeIntervalSince1970: 1_797_341_400)

        let sut = BackdatedStart(in: DateInterval(start: noon, duration: 3 * 3_600), notBefore: now - 7 * 86_400, now: now)

        #expect(sut.start == expectedStart)
    }

    // An hour and a second from noon: the middle, 12:30:00.5 PM, rounds down to 12:30 PM.
    @Test func aMomentJustOverAnHourStartsAtItsMiddleRoundedDownToTheMinute() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let noon = Date(timeIntervalSince1970: 1_797_336_000)
        let expectedStart = Date(timeIntervalSince1970: 1_797_337_800)

        let sut = BackdatedStart(in: DateInterval(start: noon, duration: 3_601), notBefore: now - 86_400, now: now)

        #expect(sut.start == expectedStart)
    }

    @Test func aMomentStartingPartWayIntoAMinuteStartsAtThatMinutesStart() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let expectedStart = twoPM

        let sut = BackdatedStart(in: DateInterval(start: twoPM + 59.5, duration: 600), notBefore: now - 86_400, now: now)

        #expect(sut.start == expectedStart)
    }

    // The last moment of a week, 3:00 to 6:00 PM, has its middle, 4:30 PM, after now.
    @Test func aStartThatWouldBeInTheFutureIsNow() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let expectedStart = now

        let sut = BackdatedStart(in: DateInterval(start: threePM, duration: 3 * 3_600), notBefore: now - 7 * 86_400, now: now)

        #expect(sut.start == expectedStart)
    }

    // The day's first moment, the hour from 3:00 PM yesterday, starts before the period does.
    @Test func aStartThatWouldBeBeforeThePeriodIsThePeriodsStart() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let periodStart = now - 86_400
        let expectedStart = periodStart

        let sut = BackdatedStart(in: DateInterval(start: now - 86_400 - 52 * 60, duration: 3_600), notBefore: periodStart, now: now)

        #expect(sut.start == expectedStart)
    }

    @Test func theRangeRunsFromThePeriodsStartToNow() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let periodStart = now - 86_400
        let expectedRange = periodStart ... now

        let sut = BackdatedStart(in: DateInterval(start: now - 3_600, duration: 3_600), notBefore: periodStart, now: now)

        #expect(sut.range == expectedRange)
    }

    // A clock set back after the charts were read.
    @Test func aPeriodStartingAfterNowLeavesNowAlone() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let expectedRange = now ... now
        let expectedStart = now

        let sut = BackdatedStart(in: DateInterval(start: now - 3_600, duration: 3_600), notBefore: now + 60, now: now)

        #expect(sut.range == expectedRange)
        #expect(sut.start == expectedStart)
    }

    @Test func aStartMovedInsideTheRangeIsTaken() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expectedStart = twoPM + 25 * 60
        let expectedRange = backdate.range

        let actual = backdate.moved(to: twoPM + 25 * 60)

        #expect(actual.start == expectedStart)
        #expect(actual.range == expectedRange)
    }

    @Test func aStartMovedIntoTheFutureIsNow() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expectedStart = now

        let actual = backdate.moved(to: now + 1)

        #expect(actual.start == expectedStart)
    }

    @Test func aStartMovedBeforeThePeriodIsThePeriodsStart() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expectedStart = now - 86_400

        let actual = backdate.moved(to: now - 86_400 - 1)

        #expect(actual.start == expectedStart)
    }

    @Test func startsAtEitherEndOfTheRangeAreTaken() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expectedStarts = [now - 86_400, now]

        let actual = [backdate.moved(to: now - 86_400).start, backdate.moved(to: now).start]

        #expect(actual == expectedStarts)
    }

    @Test func noMigraineLoggedIsNoneNear() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let sut = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)

        let actual = sut.nearestMigraine(among: [])

        #expect(actual == nil)
    }

    @Test func aMigraineLoggedWithinAnHourEitherWayIsNear() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let sut = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expected: [Date?] = [twoPM - 40 * 60, twoPM + 40 * 60]

        let actual = [sut.nearestMigraine(among: [twoPM - 40 * 60]), sut.nearestMigraine(among: [twoPM + 40 * 60])]

        #expect(actual == expected)
    }

    @Test func aMigraineLoggedExactlyAnHourAwayIsNearAndOneASecondFurtherIsNot() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let sut = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expected: [Date?] = [twoPM - 3_600, twoPM + 3_600, nil, nil]

        let actual = [twoPM - 3_600, twoPM + 3_600, twoPM - 3_601, twoPM + 3_601].map { sut.nearestMigraine(among: [$0]) }

        #expect(actual == expected)
    }

    @Test func theNearestOfSeveralMigrainesIsTheOneNamed() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let sut = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expected = twoPM + 10 * 60

        let actual = sut.nearestMigraine(among: [twoPM - 50 * 60, twoPM + 10 * 60, twoPM + 30 * 60, twoPM - 3 * 3_600])

        #expect(actual == expected)
    }

    @Test func ofTwoMigrainesAsNearTheEarlierIsNamed() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let sut = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let expected = twoPM - 20 * 60

        let actual = sut.nearestMigraine(among: [twoPM + 20 * 60, twoPM - 20 * 60])

        #expect(actual == expected)
    }

    @Test func theNearestMigraineIsMeasuredFromTheStartAsMoved() {
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
        let backdate = BackdatedStart(in: DateInterval(start: twoPM, duration: 3_600), notBefore: now - 86_400, now: now)
        let migraine = twoPM - 5 * 3_600
        let expected = migraine

        let actual = backdate.moved(to: twoPM - 4 * 3_600 - 30 * 60).nearestMigraine(among: [migraine])

        #expect(actual == expected)
    }
}
