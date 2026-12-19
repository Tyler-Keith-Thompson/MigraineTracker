import Afluent
import AfluentTesting
import BarometerService
import CalendarService
import ConcurrencyExtras
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import TrainingSetModule
import ViewInspector
@testable import InsightsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The log, the history, the calendar's load and the units are mocks the test sets; the analysis is
// the real one, over the history's readings. Each history holds, for every episode and each of its
// eight controls (the same hour a week to four weeks either side), the weather's sea-level pressure
// at the hour and a day before: 1,013 hPa a day before, and at the hour 1,005 before an episode
// (a fall of 8) and 1,013 before a control, so the fall over a day is the one pattern. The weather's
// 24-hour change and the holidays (the calendar is in the United States' region) are the three
// things with data: the fall, the rise and a holiday. The screen works the insights out after it
// appears, so each test inspects until what it waits for shows.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewTests {
    // Two migraines with the weather at their hours and a week either side count; a third from
    // yesterday has no week after it yet, so it doesn't.
    @Test func twoMigrainesSayHowManyMoreToLogUnderTheNote() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let starts = [now.addingTimeInterval(-40 * 86_400), now.addingTimeInterval(-70 * 86_400)]
                let entries = (starts + [now.addingTimeInterval(-86_400)]).map { MigraineEntry(start: $0) }
                let week: TimeInterval = 7 * 86_400
                let history: [PressureHistoryEntry] = starts.flatMap { start in
                    [-week, 0, week].flatMap { offset in
                        let hour = (start.addingTimeInterval(offset).timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                        return [hour - 86_400, hour].map { time in
                            PressureHistoryEntry.reading(
                                PressureReading(
                                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                                    timestamp: Date(timeIntervalSince1970: time),
                                    source: .weather
                                )
                            )
                        }
                    }
                }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedWords = "Log 3 more migraines and Headfront will start looking for patterns."
                let expectedNote = "These are patterns, not causes. With few episodes, some can be chance. "
                    + "This isn't medical advice: share it with your doctor."
                var actualNote: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualNote = try view.find(viewWithAccessibilityIdentifier: "insightsNote").text().string()
                    }
                }

                #expect(actualNote == expectedNote)
            }
        }
    }

    // With nothing logged, the screen asks for the main kind, the one the big button logs.
    @Test func anEmptyLogSaysHowManyOfTheMainKindToLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(nil))
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Log 5 more episodes of joint pain and Headfront will start looking for patterns."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // Five migraines after a fall, one of their forty controls after one too (a week after the
    // first): "fewer than 1 in 10" of ordinary days, in inches of mercury, an early sign on five.
    @Test func aPatternShowsAsACardWithItsCountsAndHowSure() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let starts = (0 ..< 5).map { Date(timeIntervalSince1970: lastHour - Double(40 + 30 * $0) * 86_400 + 1_200) }
                let week: TimeInterval = 7 * 86_400
                func readings(at moment: Date, fall: Double) -> [PressureHistoryEntry] {
                    let hour = (moment.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                    return [
                        PressureReading(
                            pressure: Measurement(value: 1_013, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour - 86_400),
                            source: .weather
                        ),
                        PressureReading(
                            pressure: Measurement(value: 1_013 - fall, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour),
                            source: .weather
                        )
                    ].map(PressureHistoryEntry.reading)
                }
                let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
                let history: [PressureHistoryEntry] = starts.enumerated().flatMap { index, start in
                    readings(at: start, fall: 8) + weeks.flatMap { weeks in
                        readings(at: start.addingTimeInterval(weeks * week), fall: index == 0 && weeks == 1 ? 7 : 0)
                    }
                }
                let entries = starts.map { MigraineEntry(start: $0) }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedSummary = "Checked 3 things; 1 stood out."
                let expectedSentence = "Your migraines started more often after the pressure fell 0.18 inHg or more over a day: "
                    + "5 of your 5, against fewer than 1 in 10 of your ordinary days."
                let expectedCertainty = "How sure: early sign"
                var actualSentence: String?
                var actualCertainty: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedSummary) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let card = try view.find(PatternCard.self)
                        actualSentence = try card.find(text: expectedSentence).string()
                        actualCertainty = try card.find(text: expectedCertainty).string()
                    }
                }

                #expect(actualSentence == expectedSentence)
                #expect(actualCertainty == expectedCertainty)
            }
        }
    }

    // In hectopascals and Celsius, the same history's card names the fall in the person's unit.
    @Test func aPatternIsWrittenInThePersonsUnit() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let starts = (0 ..< 5).map { Date(timeIntervalSince1970: lastHour - Double(40 + 30 * $0) * 86_400 + 1_200) }
                let week: TimeInterval = 7 * 86_400
                func readings(at moment: Date, fall: Double) -> [PressureHistoryEntry] {
                    let hour = (moment.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                    return [
                        PressureReading(
                            pressure: Measurement(value: 1_013, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour - 86_400),
                            source: .weather
                        ),
                        PressureReading(
                            pressure: Measurement(value: 1_013 - fall, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour),
                            source: .weather
                        )
                    ].map(PressureHistoryEntry.reading)
                }
                let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
                let history: [PressureHistoryEntry] = starts.flatMap { start in
                    readings(at: start, fall: 8) + weeks.flatMap { readings(at: start.addingTimeInterval($0 * week), fall: 0) }
                }
                let entries = starts.map { MigraineEntry(start: $0) }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Your migraines started more often after the pressure fell 6 hPa or more over a day: "
                    + "5 of your 5, against none of your ordinary days."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // The same pressure before every episode as before its controls: three things checked, and
    // nothing to show for them.
    @Test func weatherLikeEveryOtherDaysShowsNothingStandingOut() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let starts = (0 ..< 5).map { Date(timeIntervalSince1970: lastHour - Double(40 + 30 * $0) * 86_400 + 1_200) }
                let week: TimeInterval = 7 * 86_400
                func readings(at moment: Date) -> [PressureHistoryEntry] {
                    let hour = (moment.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                    return [hour - 86_400, hour].map { time in
                        PressureHistoryEntry.reading(
                            PressureReading(
                                pressure: Measurement(value: 1_013, unit: .hectopascals),
                                timestamp: Date(timeIntervalSince1970: time),
                                source: .weather
                            )
                        )
                    }
                }
                let weeks: [Double] = [-4, -3, -2, -1, 0, 1, 2, 3, 4]
                let history: [PressureHistoryEntry] = starts.flatMap { start in weeks.flatMap { readings(at: start.addingTimeInterval($0 * week)) } }
                let entries = starts.map { MigraineEntry(start: $0) }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Checked 3 things; none stood out yet."
                var cards: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        cards = view.findAll(PatternCard.self).count
                    }
                }

                #expect(cards == 0)
            }
        }
    }

    // Five migraines and two headaches, none with the weather around it to compare: a part for each
    // under its name, each asking for five more, until a kind is picked.
    @Test func twoKindsShowEachUnderItsNameUntilOneIsPicked() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let starts = (0 ..< 5).map { Date(timeIntervalSince1970: lastHour - Double(40 + 30 * $0) * 86_400 + 1_200) }
                let entries = starts.map { MigraineEntry(start: $0) } + [
                    MigraineEntry(start: now.addingTimeInterval(-2 * 86_400), kind: .headache),
                    MigraineEntry(start: now.addingTimeInterval(-5 * 86_400), kind: .headache)
                ]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let migraineWords = "Log 5 more migraines and Headfront will start looking for patterns."
                let headacheWords = "Log 5 more headaches and Headfront will start looking for patterns."
                var bothShown: Bool?
                var headachePicked: Bool?
                var migrainesGone: Bool?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: headacheWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: migraineWords)
                        _ = try view.find(text: "Migraine")
                        _ = try view.find(text: "Headache")
                        bothShown = try view.find(button: "All kinds").accessibilityTraits().contains(.isSelected)
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        headachePicked = try view.find(button: "Headache").accessibilityTraits().contains(.isSelected)
                        migrainesGone = (try? view.find(text: migraineWords)) == nil
                        _ = try view.find(text: headacheWords)
                    }
                }

                #expect(bothShown == true)
                #expect(headachePicked == true)
                #expect(migrainesGone == true)
            }
        }
    }

    @Test func whatThePersonNotedIsCountedUnderItsHeading() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let entries = (0 ..< 5).map { index in
                    MigraineEntry(start: now.addingTimeInterval(-Double(index + 1) * 86_400))
                        .replacingTriggers(with: Triggers(index < 2 ? [.poorSleep] : []))
                }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Before 2 of your 5 migraines, you noted poor sleep."
                var heading: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        heading = try view.find(text: "What you noted").string()
                    }
                }

                #expect(heading == "What you noted")
            }
        }
    }

    @Test func aLogThatCantBeReadSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask { () throws -> [MigraineEntry] in throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Your insights can't be shown right now. Try again later."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func aHistoryThatCantBeReadSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let entries = [MigraineEntry(start: now.addingTimeInterval(-86_400))]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { () throws -> [PressureHistoryEntry] in throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Your insights can't be shown right now. Try again later."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // The calendar only adds to the insights: when it can't be read, the rest shows. Yesterday's
    // migraine has no week after it yet, so all five are still to log.
    @Test func aCalendarThatCantBeReadLeavesTheRestShowing() async throws {
        struct CalendarUnreadable: Error { }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let entries = [MigraineEntry(start: now.addingTimeInterval(-86_400))]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { () throws -> CalendarLoad? in throw CalendarUnreadable() }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected = "Log 5 more migraines and Headfront will start looking for patterns."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // The log, the history and the calendar are read together: the history and the calendar are
    // asked while the log has yet to answer. When the screen goes away first, every read still
    // waiting is cancelled, and nothing is worked out from them.
    @Test func theReadsStartTogetherAndStopWhenTheScreenGoesAway() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logAsked = SingleValueSubject<Void>()
                let logCancelled = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in
                    let unanswered = SingleValueSubject<[MigraineEntry]>()
                    return DeferredTask {
                        try? logAsked.send()
                        do {
                            return try await unanswered.execute()
                        } catch {
                            try? logCancelled.send()
                            throw error
                        }
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyAsked = SingleValueSubject<Void>()
                let historyCancelled = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in
                    let unanswered = SingleValueSubject<[PressureHistoryEntry]>()
                    return DeferredTask {
                        try? historyAsked.send()
                        do {
                            return try await unanswered.execute()
                        } catch {
                            try? historyCancelled.send()
                            throw error
                        }
                    }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarAsked = SingleValueSubject<Void>()
                let calendarCancelled = SingleValueSubject<Void>()
                let calendarService = MockCalendarService()
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    let unanswered = SingleValueSubject<CalendarLoad?>()
                    return DeferredTask {
                        try? calendarAsked.send()
                        do {
                            return try await unanswered.execute()
                        } catch {
                            try? calendarCancelled.send()
                            throw error
                        }
                    }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }

                let sut = InsightsView()
                try await ViewHosting.host(sut) {
                    try await logAsked.execute()
                    try await historyAsked.execute()
                    try await calendarAsked.execute()
                }
                try await logCancelled.execute()
                try await historyCancelled.execute()
                try await calendarCancelled.execute()

                verify(migraineLog).entries(in: .any).called(.once)
                verify(historyStore).entries(in: .any).called(.once)
                verify(calendarService).load(in: .any, calendar: .any).called(.once)
                verify(mainKind).kind.called(.never)
            }
        }
    }
}
