import CalendarService
import Foundation
import Testing
import TrainingSetModule

// Dates from the Office of Personnel Management's published federal holiday schedules.
@Suite
struct PublicHolidaysTests {
    @Test func everyUSFederalHolidayOf2026IsAHoliday() {
        let days = [
            CalendarDay(year: 2026, month: 1, day: 1),
            CalendarDay(year: 2026, month: 1, day: 19),
            CalendarDay(year: 2026, month: 2, day: 16),
            CalendarDay(year: 2026, month: 5, day: 25),
            CalendarDay(year: 2026, month: 6, day: 19),
            CalendarDay(year: 2026, month: 7, day: 3),
            CalendarDay(year: 2026, month: 7, day: 4),
            CalendarDay(year: 2026, month: 9, day: 7),
            CalendarDay(year: 2026, month: 10, day: 12),
            CalendarDay(year: 2026, month: 11, day: 11),
            CalendarDay(year: 2026, month: 11, day: 26),
            CalendarDay(year: 2026, month: 12, day: 25)
        ]
        let expected = Array(repeating: true, count: days.count)

        let actual = days.map(PublicHolidays.unitedStatesFederal.contains)

        #expect(actual == expected)
    }

    // The day before and after each floating holiday, and the days around the fixed ones.
    @Test func theDaysAroundTheHolidaysOf2026AreNot() {
        let days = [
            CalendarDay(year: 2026, month: 1, day: 2),
            CalendarDay(year: 2026, month: 1, day: 12),
            CalendarDay(year: 2026, month: 1, day: 26),
            CalendarDay(year: 2026, month: 5, day: 18),
            CalendarDay(year: 2026, month: 7, day: 6),
            CalendarDay(year: 2026, month: 9, day: 14),
            CalendarDay(year: 2026, month: 11, day: 19),
            CalendarDay(year: 2026, month: 11, day: 27),
            CalendarDay(year: 2026, month: 12, day: 24),
            CalendarDay(year: 2026, month: 12, day: 31)
        ]
        let expected = Array(repeating: false, count: days.count)

        let actual = days.map(PublicHolidays.unitedStatesFederal.contains)

        #expect(actual == expected)
    }

    // New Year's Day 2022 fell on a Saturday, observed on Friday, December 31, 2021; Christmas 2022
    // on a Sunday, observed on Monday, December 26; Veterans Day 2029 on a Sunday, observed on
    // Monday, November 12.
    @Test func aHolidayOnAWeekendIsObservedOnTheNearestWeekday() {
        let days = [
            CalendarDay(year: 2021, month: 12, day: 31),
            CalendarDay(year: 2022, month: 12, day: 26),
            CalendarDay(year: 2029, month: 11, day: 12)
        ]
        let expected = [true, true, true]

        let actual = days.map(PublicHolidays.unitedStatesFederal.contains)

        #expect(actual == expected)
    }

    // Juneteenth became a federal holiday in 2021.
    @Test func juneteenthIsAHolidayFrom2021() {
        let days = [
            CalendarDay(year: 2020, month: 6, day: 19),
            CalendarDay(year: 2021, month: 6, day: 18),
            CalendarDay(year: 2021, month: 6, day: 19)
        ]
        let expected = [false, true, true]

        let actual = days.map(PublicHolidays.unitedStatesFederal.contains)

        #expect(actual == expected)
    }

    // May 2027 has five Mondays: Memorial Day is the 31st, not the 24th.
    @Test func memorialDayIsTheLastMondayOfMay() {
        let days = [CalendarDay(year: 2027, month: 5, day: 24), CalendarDay(year: 2027, month: 5, day: 31)]
        let expected = [false, true]

        let actual = days.map(PublicHolidays.unitedStatesFederal.contains)

        #expect(actual == expected)
    }

    // The holidays are known for the US alone; elsewhere, and with no region, they are missing.
    @Test(arguments: [("en_US", true), ("es_US", true), ("en_GB", false), ("fr_CA", false), ("en", false)])
    func theHolidaysKnownAreTheUSFederalOnesInTheUSAndNoneElsewhere(identifier: String, isUnitedStates: Bool) {
        let expected: PublicHolidays? = isUnitedStates ? .unitedStatesFederal : nil

        let actual = PublicHolidays.known(in: Locale(identifier: identifier))

        #expect(actual == expected)
    }
}
