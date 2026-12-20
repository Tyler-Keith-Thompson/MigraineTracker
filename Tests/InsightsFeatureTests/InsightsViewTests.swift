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
    // yesterday has no weather at its hour, though the history reaches past it to an hour ago, so it
    // doesn't, and the screen says why.
    @Test func twoMigrainesSayHowManyMoreToLogUnderTheNote() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let starts = [now.addingTimeInterval(-40 * 86_400), now.addingTimeInterval(-70 * 86_400)]
                let entries = (starts + [now.addingTimeInterval(-86_400)]).map { MigraineEntry(start: $0) }
                let week: TimeInterval = 7 * 86_400
                let lastReading = PressureHistoryEntry.reading(
                    PressureReading(
                        pressure: Measurement(value: 1_013, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3_600),
                        source: .weather
                    )
                )
                let history: [PressureHistoryEntry] = [lastReading] + starts.flatMap { start in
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
                let expectedWords = "You've logged 3 migraines. Headfront can compare 2 of them with ordinary days so far. "
                    + "Headfront has no weather from when 1 of them started. Log 3 more migraines and Headfront will start looking for patterns."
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
                let expected = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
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
                let migraineWords = "You've logged 5 migraines. Headfront has no weather from when they started. "
                    + "Log 5 more migraines and Headfront will start looking for patterns."
                let headacheWords = "You've logged 2 headaches. Headfront has no weather from when they started. "
                    + "Log 5 more headaches and Headfront will start looking for patterns."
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
    // migraine has no weather at its hour, so all five are still to log.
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
                let expected = "You've logged 1 migraine. Headfront has no weather from when it started. "
                    + "Log 5 more migraines and Headfront will start looking for patterns."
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

    // Five migraines at 02:20 on every other day of the last nine, with every hour of the weather of
    // the 40 days before now: the pressure 8 hPa lower from midnight to 06:00 on those days and every
    // sixteenth day, and falling 0.9 hPa an hour from midnight to 10:00 on the days between those, so
    // over a day it fell on 4 of the 31 ordinary days with a day's change (about 1 in 8) and fast on 2
    // of 32 (about 1 in 16), and both before each migraine. The one from eight days ago has its week
    // after; the other four wait for theirs, the latest until Dec 22, when the fifth can be used. The
    // latest three are looked at together: both falls came before all three, so one card each,
    // rarest first, counting the three, too early to tell.
    @Test func recentMigrainesSayWhyTheyWaitAndShowAnEarlyLook() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
                let starts = [0.0, 2, 4, 6, 8].map { Date(timeIntervalSince1970: today - $0 * 86_400 + 2 * 3_600 + 1_200) }
                let history: [PressureHistoryEntry] = (0 ... 40 * 24).map { hoursBefore in
                    let hour = lastHour - Double(hoursBefore)
                    let day = Int(hour / 24)
                    let daysAgo = Int(today / 86_400) - day
                    let sharp = (daysAgo <= 8 && daysAgo % 2 == 0 || day % 16 == 0) && Int(hour) % 24 < 6
                    let slow = day % 16 == 8 && Int(hour) % 24 < 10
                    return .reading(
                        PressureReading(
                            pressure: Measurement(
                                value: sharp ? 1_005 : slow ? 1_013 - 0.9 * Double(Int(hour) % 24 + 1) : 1_013,
                                unit: .hectopascals
                            ),
                            timestamp: Date(timeIntervalSince1970: hour * 3_600),
                            source: .weather
                        )
                    )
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
                let expectedWait = "You've logged 5 migraines. Headfront can compare 1 of them with ordinary days so far. Headfront compares "
                    + "each with the same hour in the weeks before and after it, so it can use one once the weeks after it are in. "
                    + "Patterns can start on Dec 22."
                let expectedHeading = "Your latest migraines"
                let expectedFirst = "Before 3 of your 3 latest migraines, the pressure fell 0.09 inHg or more in 3 hours. "
                    + "That happens on about 1 in 16 of your ordinary days."
                let expectedSecond = "Before 3 of your 3 latest migraines, the pressure fell 0.18 inHg or more over a day. "
                    + "That happens on about 1 in 8 of your ordinary days."
                let expectedCertainty = "How sure: too early to tell; 3 migraines are not a pattern yet."
                let expectedCards = 2
                var actualSentences: [String] = []
                var actualCertainty: String?
                var actualCards: Int?
                var actualHeading: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWait) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let cards = view.findAll(PatternCard.self)
                        actualCards = cards.count
                        actualSentences = try cards.prefix(2).map { try $0.vStack().text(0).string() }
                        actualCertainty = try cards.first?.vStack().text(1).string()
                        actualHeading = try view.find(text: expectedHeading).string()
                    }
                }

                #expect(actualSentences == [expectedFirst, expectedSecond])
                #expect(actualCertainty == expectedCertainty)
                #expect(actualCards == expectedCards)
                #expect(actualHeading == expectedHeading)
            }
        }
    }

    // Five migraines a month or more ago, every eighth day at 02:20, and a sixth two days ago, with
    // every hour of the weather from the 82 days before now: the pressure 8 hPa lower from midnight to
    // 06:00 every eighth day, the days the migraines started, and on none of their controls. The five
    // give two patterns; the sixth, waiting for its week after, shows under "Your latest migraine",
    // its two falls rare on its ordinary days: each came on 4 of the 74 or 75 with an answer, the
    // older low days, about 1 in 19.
    @Test func patternsLeadAndTheMigraineStillWaitingShowsUnderThem() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
                let starts = [42.0, 34, 26, 18, 10, 2].map { Date(timeIntervalSince1970: today - $0 * 86_400 + 2 * 3_600 + 1_200) }
                let history: [PressureHistoryEntry] = (0 ... 1_983).map { hoursBefore in
                    let hour = lastHour - Double(hoursBefore)
                    let low = Int(hour / 24) % 8 == 0 && Int(hour) % 24 < 6
                    return .reading(
                        PressureReading(
                            pressure: Measurement(value: low ? 1_005 : 1_013, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour * 3_600),
                            source: .weather
                        )
                    )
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
                let expectedSummary = "Checked 4 things; 2 stood out."
                let expectedLatest = [
                    "Before your migraine on Dec 13, the pressure fell 0.09 inHg or more in 3 hours. "
                        + "That happens on about 1 in 19 of your ordinary days.",
                    "Before your migraine on Dec 13, the pressure fell 0.18 inHg or more over a day. "
                        + "That happens on about 1 in 19 of your ordinary days."
                ]
                let expectedCertainties = ["How sure: too early to tell; 1 migraine is not a pattern."]
                var actualLatest: [String] = []
                var actualCertainties: [String] = []
                var actualPatterns: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedSummary) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Your latest migraine")
                        let cards = view.findAll(PatternCard.self)
                        let sentences = try cards.map { try $0.vStack().text(0).string() }
                        actualPatterns = sentences.filter { $0.hasPrefix("Your migraines started more often") }.count
                        actualLatest = sentences.filter { $0.hasPrefix("Before your migraine") }
                        actualCertainties = Array(Set(try cards.suffix(2).map { try $0.vStack().text(1).string() }))
                    }
                }

                #expect(actualPatterns == 2)
                #expect(actualLatest == expectedLatest)
                #expect(actualCertainties == expectedCertainties)
            }
        }
    }

    // One migraine yesterday, the pressure the same every hour of the 30 days before: it waits for
    // its week after, and nothing came before it that is rare on ordinary days, which the screen
    // says.
    @Test func oneMigraineWithNothingRareBeforeItSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let entries = [MigraineEntry(start: now.addingTimeInterval(-86_400))]
                let history: [PressureHistoryEntry] = (0 ... 30 * 24).map { hoursBefore in
                    .reading(
                        PressureReading(
                            pressure: Measurement(value: 1_013, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: (lastHour - Double(hoursBefore)) * 3_600),
                            source: .weather
                        )
                    )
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
                let expectedWait = "You've logged 1 migraine. Headfront compares your migraine with the same hour in the weeks before and "
                    + "after it, so it can use it once the weeks after it are in. Log 4 more migraines and Headfront will start looking for "
                    + "patterns."
                let expected = "Nothing Headfront checks stood out before your migraine on Dec 14."
                var actual: String?
                var actualCards: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWait) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                        actualCards = view.findAll(PatternCard.self).count
                    }
                }

                #expect(actual == expected)
                #expect(actualCards == 0)
            }
        }
    }
}
