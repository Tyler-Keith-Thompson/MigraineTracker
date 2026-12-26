import Afluent
import AfluentTesting
import Announcements
import BarometerService
import CalendarService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import Hunches
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SummaryWriting
import SwiftUI
import Testing
import TrainingSetModule
import ViewInspector
import WeatherHistory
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                // The person began logging with the earlier of the two, so its weeks before aren't known.
                let expectedWords = [
                    "You've logged 3 migraines; 1 can be compared so far.",
                    "1 has no weather from when it started; 1 came too soon after you started logging.",
                    "Log 4 more migraines and Headfront will start looking for patterns."
                ]
                let expectedNote = "Patterns, not causes. Not medical advice."
                var actualWords: [String] = []
                var actualNote: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords[2]) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "waiting").findAll(ViewType.Text.self).map { try $0.string() }
                        actualNote = try view.find(viewWithAccessibilityIdentifier: "insightsNote").find(ViewType.Text.self).string()
                    }
                }

                #expect(actualWords == expectedWords)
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(nil))
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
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
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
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
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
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
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let migraineWords = "You've logged 5 migraines."
                let headacheWords = "You've logged 2 headaches."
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

    @Test func whatThePersonNotedIsClosedUnderItsCountUntilOpened() async throws {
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expected = "Before 2 of your 5 migraines, you noted poor sleep."
                let expectedHeading = "What you noted (1)"
                var closedShowsIt: Bool?
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedHeading) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        closedShowsIt = (try? view.find(text: expected)) != nil
                        try view.find(viewWithAccessibilityIdentifier: "noted").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                // Closed until opened, its count in its heading.
                #expect(closedShowsIt == false)
                #expect(actual == expected)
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask { () throws -> [MigraineEntry] in throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { () throws -> [PressureHistoryEntry] in throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { () throws -> CalendarLoad? in throw CalendarUnreadable() }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expected = [
                    "You've logged 1 migraine.",
                    "It has no weather from when it started.",
                    "Log 5 more migraines and Headfront will start looking for patterns."
                ]
                var actual: [String] = []

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected[1]) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "waiting").findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // Health adds events rather than making the insights: a read that fails leaves the rest showing.
    @Test func aHealthReadThatFailsLeavesTheRestShowing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let entries = [MigraineEntry(start: now.addingTimeInterval(-86_400))]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in
                    DeferredTask { () throws -> HealthSamples in throw HealthServiceError.cannotRead }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expected = [
                    "You've logged 1 migraine.",
                    "It has no weather from when it started.",
                    "Log 5 more migraines and Headfront will start looking for patterns."
                ]
                var actual: [String] = []

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected[1]) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "waiting").findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // Ten migraines at 10:20 on the first day of ten 28-day cycles in a row, the last 30 days ago,
    // each cycle's first five days a flow record each, with the weather at each migraine's hour and
    // its controls' but no change over a day. The person began logging with the first, so its weeks
    // before can't be compared and nine have data. The flow is compared with the weeks 1 to 3 either
    // side (days 7, 14 and 21 of a cycle), none a flow day: it came before all nine and none of their
    // controls, an early sign on nine. A holiday is the other thing with data. Health is read from 62 days
    // before the year and four weeks the history reaches back, so the usual values and the cycle
    // before the first hour are there.
    @Test func aHealthPatternShowsAsACardInPlainWords() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let day: TimeInterval = 86_400
                let today = (now.timeIntervalSince1970 / day).rounded(.down) * day
                let cycleStarts = (-1 ... 12).map { today - Double(30 + 28 * $0) * day }
                let starts = cycleStarts[1 ... 10].map { Date(timeIntervalSince1970: $0 + 10 * 3_600 + 20 * 60) }
                let weeks: [Double] = [-4, -3, -2, -1, 0, 1, 2, 3, 4]
                let history: [PressureHistoryEntry] = starts.flatMap { start in
                    weeks.map { weeks in
                        let hour = (start.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600 + weeks * 7 * day
                        return PressureHistoryEntry.reading(PressureReading(
                            pressure: Measurement(value: 1_013, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour),
                            source: .weather
                        ))
                    }
                }
                let flow = cycleStarts.flatMap { cycleStart in
                    (0 ..< 5).map { offset in
                        let dayStart = Date(timeIntervalSince1970: cycleStart + Double(offset) * day)
                        return HealthSample(start: dayStart, end: dayStart.addingTimeInterval(day), value: 1)
                    }
                }.filter { $0.start < now }
                let entries = starts.map { MigraineEntry(start: $0) }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in
                    DeferredTask { HealthSamples([.menstrualFlow: flow]) }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedSentence = "Your migraines started more often on days of your period: "
                    + "9 of the 9 with data, against none of your ordinary days."
                let expectedCertainty = "How sure: early sign"
                let expectedChecked = "Checked 2 things; 1 stood out."
                let expectedSpan = DateInterval(start: now.addingTimeInterval(-(393 + 62) * day), end: now)
                var actualCertainty: String?
                var actualChecked: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedSentence) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualCertainty = try view.find(text: expectedCertainty).string()
                        actualChecked = try view.find(text: expectedChecked).string()
                    }
                }

                #expect(actualCertainty == expectedCertainty)
                #expect(actualChecked == expectedChecked)
                verify(healthService).healthSamples(in: .value(expectedSpan)).called(.once)
            }
        }
    }

    // The log, the history, the calendar and Health are read together: the history, the calendar and
    // Health are asked while the log has yet to answer. When the screen goes away first, the reads go
    // on and their insights are kept, so the screen made next shows them at once, reading nothing.
    @Test func theReadsStartTogetherAndGoOnWhenTheScreenGoesAwaySoTheNextScreenShowsTheirAnswer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logAsked = SingleValueSubject<Void>()
                let logAnswer = SingleValueSubject<[MigraineEntry]>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        try? logAsked.send()
                        return try await logAnswer.execute()
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(nil))
                Container.mainPainKindPreference.register { mainKind }
                let historyAsked = SingleValueSubject<Void>()
                let historyAnswer = SingleValueSubject<[PressureHistoryEntry]>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        try? historyAsked.send()
                        return try await historyAnswer.execute()
                    }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarAsked = SingleValueSubject<Void>()
                let calendarAnswer = SingleValueSubject<CalendarLoad?>()
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask {
                        try? calendarAsked.send()
                        return try await calendarAnswer.execute()
                    }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthAsked = SingleValueSubject<Void>()
                let healthAnswer = SingleValueSubject<HealthSamples>()
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in
                    DeferredTask {
                        try? healthAsked.send()
                        return try await healthAnswer.execute()
                    }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expected = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                var actual: String?

                let left = InsightsView()
                try await ViewHosting.host(left.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await logAsked.execute()
                    try await historyAsked.execute()
                    try await calendarAsked.execute()
                    try await healthAsked.execute()
                }
                try logAnswer.send([])
                try historyAnswer.send([])
                try calendarAnswer.send(nil)
                try healthAnswer.send(HealthSamples())
                let model = Container.insightsModel()
                try await wait(until: await MainActor.run { model.state != .loading }, timeout: .seconds(5))
                let sut = InsightsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(migraineLog).entries(in: .any).called(.once)
                verify(historyStore).entries(in: .any).called(.once)
                verify(calendarService).load(in: .any, calendar: .any).called(.once)
                verify(healthService).healthSamples(in: .any).called(.once)
            }
        }
    }

    // Five migraines at 02:20 on every other day of the last nine, with every hour of the weather of
    // the 40 days before now: the pressure 8 hPa lower from midnight to 06:00 on those days and every
    // sixteenth day, and falling 0.9 hPa an hour from midnight to 10:00 on the days between those, so
    // over a day it fell on 4 of the 31 ordinary days with a day's change (about 1 in 8) and fast on 2
    // of 32 (about 1 in 16), and both before each migraine. The one from eight days ago has its week
    // after; the other four wait for theirs, the latest until Dec 22, when the fifth can be used. The
    // latest three are looked at together under the summary: the pressure fell 8 hPa over 12 hours
    // around all three, as it seldom did by 02:00 on their ordinary days, counting the three, too
    // early to tell. Both falls over a day and in 3 hours came before all three too, and as the
    // summary says a fall over 12 hours, neither of them, both show under "Also before them".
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
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedWait = "Patterns can start on Dec 22."
                let expectedHeading = "Your latest migraines"
                let expectedCertainty = "How sure: too early to tell; 3 migraines are not a pattern yet."
                let expectedSummary = "Around all 3 of your latest migraines, the pressure fell about 0.24 inHg over 12 hours; "
                    + "that's unusual for your nights."
                let expectedCards = 3
                var actualAlsoBefore: Int?
                var actualWindowNotes: Int?
                var actualEpisodeCards: Int?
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
                        try view.find(viewWithAccessibilityIdentifier: "alsoBefore").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        // The summary leads, a paragraph of its own, then the cards.
                        let summaries = try view.findAll(WeatherSummaryParagraph.self).map {
                            (try $0.find(ViewType.Text.self).string(), try $0.find(CertaintyLabel.self).find(ViewType.Text.self).string())
                        }
                        let cards = try view.findAll(PatternCard.self).map {
                            (try $0.find(ViewType.Text.self).string(), try $0.find(CertaintyLabel.self).find(ViewType.Text.self).string())
                        }
                        actualCards = summaries.count + cards.count
                        actualSentences = (summaries + cards).map(\.0)
                        actualAlsoBefore = view.findAll(ViewType.Text.self) { try $0.string() == "Also before them (2)" }.count
                        actualWindowNotes = view.findAll(ViewType.Text.self) { try $0.string() == InsightsCopy.windowNote }.count
                        actualEpisodeCards = view.findAll(EpisodeCard.self).count
                        actualCertainty = (summaries + cards).first?.1
                        actualHeading = try view.find(text: expectedHeading).string()
                    }
                }

                #expect(actualSentences.first == expectedSummary)
                #expect(actualSentences.count == 3)
                #expect(actualAlsoBefore == 1)
                // Which hours the cards read is in the method notes, hidden until asked for.
                #expect(actualWindowNotes == 0)
                #expect(actualEpisodeCards == 3)
                #expect(actualCertainty == expectedCertainty)
                #expect(actualCards == expectedCards)
                #expect(actualHeading == expectedHeading)
            }
        }
    }

    // Five migraines a month or more ago, every eighth day at 02:20, and a sixth two days ago, with
    // every hour of the weather from the 82 days before now: the pressure 8 hPa lower from midnight to
    // 06:00 every eighth day, the days the migraines started, and on none of their controls. The five
    // give two patterns; the sixth, waiting for its week after, shows under "Your latest migraine":
    // its summary says the pressure fell over 12 hours, too early to tell, and its two falls over a
    // day and in 3 hours, rare on its ordinary days, show as early signs under it.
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
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedSummary = "Checked 4 things; 2 stood out."
                let expectedSummaries = 1
                let expectedSigns = 2
                let expectedCertainties = ["How sure: too early to tell; 1 migraine is not a pattern."]
                var actualSummaries: Int?
                var actualSigns: Int?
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
                        try view.find(viewWithAccessibilityIdentifier: "alsoBefore").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Your latest migraine")
                        let sentences = try view.findAll(PatternCard.self).map { try $0.find(ViewType.Text.self).string() }
                        actualPatterns = sentences.filter { $0.hasPrefix("Your migraines started more often") }.count
                        actualSigns = sentences.filter { $0.hasPrefix("Before your migraine") }.count
                        let summaries = try view.findAll(WeatherSummaryParagraph.self).filter {
                            try $0.find(ViewType.Text.self).string().hasPrefix("Around your migraine")
                        }
                        actualSummaries = summaries.count
                        actualCertainties = try summaries.map { try $0.find(CertaintyLabel.self).find(ViewType.Text.self).string() }
                    }
                }

                #expect(actualPatterns == 2)
                #expect(actualSummaries == expectedSummaries)
                #expect(actualSigns == expectedSigns)
                #expect(actualCertainties == expectedCertainties)
            }
        }
    }

    // One migraine yesterday, the pressure the same every hour of the 30 days before: it waits for
    // its week after, and nothing came before it that is rare on ordinary days. The summary still
    // says what the weather around it did, naming only the pressure, the one part a history of
    // pressure alone holds, and a card shows the weather around the migraine.
    @Test func oneMigraineWithNothingRareBeforeItSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = [
                    MigraineEntry(start: now.addingTimeInterval(-86_400)),
                    MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)
                ]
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedWait = "It waits for the weeks after it."
                let expected = "Around your migraine, the pressure didn't change much."
                var actual: String?
                var actualCards: Int?
                var actualEpisodeCards: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWait) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                        // The summary, a paragraph of its own, and any cards.
                        actualCards = view.findAll(WeatherSummaryParagraph.self).count + view.findAll(PatternCard.self).count
                        actualEpisodeCards = view.findAll(EpisodeCard.self).count
                    }
                }

                #expect(actual == expected)
                #expect(actualCards == 1)
                #expect(actualEpisodeCards == 1)
                verify(summaryWriter).write(.any).called(.once)
            }
        }
    }

    // One migraine yesterday, the history of the pressure starting 3 hours before it: no change over
    // 12 hours around it and no ordinary day to rate anything against, so nothing was checked. The
    // screen says it needs more days rather than "Checked 0 things", and a card still shows the
    // pressure at the migraine.
    @Test func oneMigraineWithNothingCheckedSaysItNeedsMoreDays() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                // A headache logged long before, outside the history: the person has logged since then.
                let entries = [
                    MigraineEntry(start: now.addingTimeInterval(-86_400)),
                    MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)
                ]
                let history: [PressureHistoryEntry] = (0 ... 27).map { hoursBefore in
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
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expected = "Headfront needs a few more days of logging to compare this migraine with your ordinary days."
                var actual: String?
                var actualCards: Int?
                var actualEpisodeCards: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                        // The summary, a paragraph of its own, and any cards.
                        actualCards = view.findAll(WeatherSummaryParagraph.self).count + view.findAll(PatternCard.self).count
                        actualEpisodeCards = view.findAll(EpisodeCard.self).count
                    }
                }

                #expect(actual == expected)
                #expect(actualCards == 1)
                #expect(actualEpisodeCards == 1)
                verify(summaryWriter).write(.any).called(.never)
            }
        }
    }

    // One migraine yesterday, the pressure 1,013 hPa over the 30 days before but for its fall around
    // it: 4 hPa over the 12 hours to its hour, then 6 more over the 10 after, to the lowest of the
    // week, back up over the 30 after that. The migraine shares the fall over 12 hours and the low,
    // so the summary goes to the writer, whose words the screen shows over the template's.
    @Test func theSummaryIsTheWritersWords() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let start = now.addingTimeInterval(-86_400)
                let migraineHour = (start.timeIntervalSince1970 / 3_600).rounded(.down)
                let entries = [MigraineEntry(start: start)]
                let history: [PressureHistoryEntry] = (0 ... 30 * 24).map { hoursBefore in
                    let hour = lastHour - Double(hoursBefore)
                    let offset = hour - migraineHour
                    let level = switch offset {
                    case -12 ... 0: 1_013 - 4 * (offset + 12) / 12
                    case 1 ... 10: 1_009 - 0.6 * offset
                    case 11 ... 40: 1_003 + 10 * (offset - 10) / 30
                    default: 1_013.0
                    }
                    return .reading(
                        PressureReading(
                            pressure: Measurement(value: level, unit: .hectopascals),
                            timestamp: Date(timeIntervalSince1970: hour * 3_600),
                            source: .weather
                        )
                    )
                }
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let written = "Both the fall and the low came around your migraine."
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willReturn(written)
                Container.summaryWriter.register { summaryWriter }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedTemplate = "Around your migraine, the pressure was falling and kept falling for about 10 hours, to the lowest of the "
                    + "week (about 1003 hPa)."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: written) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(ViewType.Text.self, where: { try $0.string() == written }).string()
                    }
                }

                #expect(actual == written)
                verify(summaryWriter).write(.matching { $0.template == expectedTemplate }).called(.once)
            }
        }
    }
}
