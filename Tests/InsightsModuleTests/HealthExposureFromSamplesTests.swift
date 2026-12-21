// The Health events read from the training set's examples, built from Health samples, so a rule
// that holds for each example holds for the hours Insights compares. Each test is self-contained;
// see HealthExposureTests.swift for the events over features given directly.

import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: Health events from samples")
struct HealthExposureFromSamplesTests {
    // Four drinks logged at 20:00 every 35 days, a weather reading every 3 hours over 140 days. The
    // log before each is 35 days back, past the 30 spans a usual value reads, so the 24 hours after
    // each log have no usual value: those hours have no answer, rather than an exposure the hours
    // without a log could never match. From 7 spans after a log to 31 the log gives a usual value
    // (none, the median of mostly empty spans), and the hours read as no drinks.
    @Test func drinksLoggedEveryFiveWeeksWithNoUsualValueGiveNoAnswerInTheDayAfterEachLog() throws {
        let midnight = Date(timeIntervalSince1970: 1_767_225_600)
        let day: TimeInterval = 86_400
        let entries = (0 ..< 140 * 8).map { index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(index) * 3 * 3_600),
                source: .weather
            ))
        }
        let logs = (0 ..< 4).map { midnight.addingTimeInterval(Double(35 * $0) * day + 20 * 3_600) }
        let health = HealthSamples([.alcoholicBeverages: logs.map { HealthSample(start: $0, end: $0, value: 4) }])
        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(140 * day), health: health)
        func isWithinADayAfterALog(_ hour: Date) -> Bool {
            logs.contains { hour >= $0 && hour < $0.addingTimeInterval(day) }
        }
        let expectedAfterALog: Set<Bool?> = [nil]
        let expectedOtherwise: Set<Bool?> = [nil, false]

        let answers = sut.examples.map { (hour: $0.hour, answer: Exposure.alcoholicDrinks.isPresent(in: $0.features)) }

        let actualAfterALog = Set(answers.filter { isWithinADayAfterALog($0.hour) }.map(\.answer))
        let actualOtherwise = Set(answers.filter { !isWithinADayAfterALog($0.hour) }.map(\.answer))
        #expect(actualAfterALog == expectedAfterALog)
        #expect(actualOtherwise == expectedOtherwise)
    }
}
