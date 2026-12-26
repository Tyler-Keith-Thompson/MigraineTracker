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
// The Health figures on an episode's card. The early look is InsightsViewDisclosureTests.swift's:
// five migraines at 02:20 on every other day of the last nine, the pressure 8 hPa lower from
// midnight to 06:00 on their days and every sixteenth, falling slowly every sixteenth between; the
// latest three looked at, each with a card. The latest noted stress and the one two days before poor
// sleep; the third nothing. Health holds, for each of the 40 days before, a heart rate variability of
// 50 ms and a resting heart rate of 58 at 01:00, 38 and 64 on the latest's morning, and a night from
// 19:30 to 01:00 with 45 minutes of deep sleep from 21:00 and 15 awake from 23:00. A night read before
// noon has no bedtime or wake time against the usual, so neither shows. The screen works the insights
// out after it appears, so each test inspects until the cards show, then opens each.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewEpisodeHealthTests {
    // The stress card shows the heart rate variability and the resting heart rate beside their
    // usual, and the night; the poor sleep card the night in detail; the third card none. VoiceOver
    // reads each figure by its name and unit.
    @Test func eachCardNotingStressOrPoorSleepShowsTheHealthFiguresBeforeItBesideTheUsual() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
                let daysAgo: [Double] = [0, 2, 4, 6, 8]
                let starts: [Date] = daysAgo.map { (days: Double) -> Date in Date(timeIntervalSince1970: today - days * 86_400 + 8_400) }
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
                let noted: [Set<Trigger>] = [[.stress], [.poorSleep], [], [], []]
                let entries = zip(starts, noted).map { start, triggers in MigraineEntry(start: start).replacingTriggers(with: Triggers(triggers)) }
                // Each day's morning at 01:00, from the latest migraine's back 40 days.
                let mornings = (0 ... 40).map { today - Double($0) * 86_400 + 3_600 }
                func samples(_ value: (Int) -> Double, from start: TimeInterval, to end: TimeInterval) -> [HealthSample] {
                    mornings.enumerated().map { index, morning in
                        HealthSample(
                            start: Date(timeIntervalSince1970: morning + start),
                            end: Date(timeIntervalSince1970: morning + end),
                            value: value(index)
                        )
                    }
                }
                let allSamples: [HealthDataType: [HealthSample]] = [
                    .heartRateVariability: samples({ $0 == 0 ? 38 : 50 }, from: -60, to: 0),
                    .restingHeartRate: samples({ $0 == 0 ? 64 : 58 }, from: -60, to: 0),
                    .sleep: samples({ _ in 1 }, from: -5.5 * 3_600, to: 0),
                    .deepSleep: samples({ _ in 1 }, from: -4 * 3_600, to: -3.25 * 3_600),
                    .sleepAwake: samples({ _ in 1 }, from: -2 * 3_600, to: -1.75 * 3_600)
                ]
                let shared: Set<HealthDataType> = [.heartRateVariability, .restingHeartRate, .sleep, .deepSleep, .sleepAwake]
                let health = HealthSamples(allSamples.filter { shared.contains($0.key) })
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
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { health }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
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
                let expectedText: [[String]] = [
                    [
                        "You noted stress. Health recorded before it:",
                        "Heart rate variability 38\u{00A0}ms; your usual 50\u{00A0}ms",
                        "Resting heart rate 64\u{00A0}bpm; your usual 58\u{00A0}bpm",
                        "Sleep 5\u{00A0}h 30\u{00A0}min"
                    ],
                    [
                        "You noted poor sleep. Health recorded before it:",
                        "Sleep 5\u{00A0}h 30\u{00A0}min",
                        "Deep sleep 45\u{00A0}min",
                        "Awake in the night 15\u{00A0}min"
                    ]
                ]
                let expectedSpoken: [[String]] = [
                    [
                        "You noted stress. Health recorded before it:",
                        "Heart rate variability 38 milliseconds; your usual 50 milliseconds",
                        "Resting heart rate 64 beats a minute; your usual 58 beats a minute",
                        "Sleep 5 hours 30 minutes"
                    ],
                    [
                        "You noted poor sleep. Health recorded before it:",
                        "Sleep 5 hours 30 minutes",
                        "Deep sleep 45 minutes",
                        "Awake in the night 15 minutes"
                    ]
                ]
                let expectedStarts = Array(starts.prefix(3))
                var actualStarts: [Date] = []
                var actualText: [[String]] = []
                var actualSpoken: [[String]] = []
                var actualThirdCard: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(EpisodeCard.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    for index in 0 ..< 3 {
                        try await inspection.inspect { view in
                            let card = view.findAll(EpisodeCard.self)[index]
                            try card.find(viewWithAccessibilityIdentifier: "episodeCard").find(ViewType.Button.self).tap()
                        }
                    }
                    try await inspection.inspect { view in
                        let cards = view.findAll(EpisodeCard.self)
                        actualStarts = try cards.map { try $0.actualView().weather.start }
                        for card in cards.prefix(2) {
                            let figures = try card.find(viewWithAccessibilityIdentifier: "episodeHealth").findAll(ViewType.Text.self)
                            actualText.append(try figures.map { try $0.string() })
                            // The heading has no label of its own, so VoiceOver reads its words.
                            actualSpoken.append(try figures.map { text in try (try? text.accessibilityLabel().string()) ?? text.string() })
                        }
                        actualThirdCard = cards[2].findAll(where: { (try? $0.accessibilityIdentifier()) == "episodeHealth" }).count
                    }
                }

                #expect(actualStarts == expectedStarts)
                #expect(actualText == expectedText)
                #expect(actualSpoken == expectedSpoken)
                #expect(actualThirdCard == 0)
            }
        }
    }

    // With the heart rate variability alone shared, the stress card shows it and leaves the resting
    // heart rate and the night out rather than showing them as 0, and the poor sleep card, with none
    // of its figures, shows no Health at all.
    @Test func aFigureHealthHoldsNothingForIsLeftOutNeverShownAsZero() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
                let daysAgo: [Double] = [0, 2, 4, 6, 8]
                let starts: [Date] = daysAgo.map { (days: Double) -> Date in Date(timeIntervalSince1970: today - days * 86_400 + 8_400) }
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
                let noted: [Set<Trigger>] = [[.stress], [.poorSleep], [], [], []]
                let entries = zip(starts, noted).map { start, triggers in MigraineEntry(start: start).replacingTriggers(with: Triggers(triggers)) }
                // Each day's morning at 01:00, from the latest migraine's back 40 days.
                let mornings = (0 ... 40).map { today - Double($0) * 86_400 + 3_600 }
                func samples(_ value: (Int) -> Double, from start: TimeInterval, to end: TimeInterval) -> [HealthSample] {
                    mornings.enumerated().map { index, morning in
                        HealthSample(
                            start: Date(timeIntervalSince1970: morning + start),
                            end: Date(timeIntervalSince1970: morning + end),
                            value: value(index)
                        )
                    }
                }
                let allSamples: [HealthDataType: [HealthSample]] = [
                    .heartRateVariability: samples({ $0 == 0 ? 38 : 50 }, from: -60, to: 0),
                    .restingHeartRate: samples({ $0 == 0 ? 64 : 58 }, from: -60, to: 0),
                    .sleep: samples({ _ in 1 }, from: -5.5 * 3_600, to: 0),
                    .deepSleep: samples({ _ in 1 }, from: -4 * 3_600, to: -3.25 * 3_600),
                    .sleepAwake: samples({ _ in 1 }, from: -2 * 3_600, to: -1.75 * 3_600)
                ]
                let shared: Set<HealthDataType> = [.heartRateVariability]
                let health = HealthSamples(allSamples.filter { shared.contains($0.key) })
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
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { health }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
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
                    "You noted stress. Health recorded before it:",
                    "Heart rate variability 38\u{00A0}ms; your usual 50\u{00A0}ms"
                ]
                var actual: [String] = []
                var actualPoorSleepCard: Int?
                var actualZeros: [String] = []

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(EpisodeCard.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    for index in 0 ..< 3 {
                        try await inspection.inspect { view in
                            let card = view.findAll(EpisodeCard.self)[index]
                            try card.find(viewWithAccessibilityIdentifier: "episodeCard").find(ViewType.Button.self).tap()
                        }
                    }
                    try await inspection.inspect { view in
                        let cards = view.findAll(EpisodeCard.self)
                        let figures = try cards[0].find(viewWithAccessibilityIdentifier: "episodeHealth").findAll(ViewType.Text.self)
                        actual = try figures.map { try $0.string() }
                        actualPoorSleepCard = cards[1].findAll(where: { (try? $0.accessibilityIdentifier()) == "episodeHealth" }).count
                        actualZeros = try cards.flatMap { try $0.findAll(ViewType.Text.self).map { try $0.string() } }
                            .filter { $0.contains(" 0\u{00A0}") || $0.hasPrefix("0\u{00A0}") }
                    }
                }

                #expect(actual == expected)
                #expect(actualPoorSleepCard == 0)
                #expect(actualZeros.isEmpty)
            }
        }
    }

    // Never asked to share Health, or its use turned off in Settings: the cards show no Health figure,
    // and each open card shows the weather lines alone, in any order, as it would with no trigger noted.
    @Test(arguments: [false, true])
    func withHealthNotSharedOrSwitchedOffNoFigureShowsAndTheCardIsUnchanged(switchedOff: Bool) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down)
                let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
                let daysAgo: [Double] = [0, 2, 4, 6, 8]
                let starts: [Date] = daysAgo.map { (days: Double) -> Date in Date(timeIntervalSince1970: today - days * 86_400 + 8_400) }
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
                let noted: [Set<Trigger>] = [[.stress], [.poorSleep], [], [], []]
                let entries = zip(starts, noted).map { start, triggers in MigraineEntry(start: start).replacingTriggers(with: Triggers(triggers)) }
                // Each day's morning at 01:00, from the latest migraine's back 40 days.
                let mornings = (0 ... 40).map { today - Double($0) * 86_400 + 3_600 }
                func samples(_ value: (Int) -> Double, from start: TimeInterval, to end: TimeInterval) -> [HealthSample] {
                    mornings.enumerated().map { index, morning in
                        HealthSample(
                            start: Date(timeIntervalSince1970: morning + start),
                            end: Date(timeIntervalSince1970: morning + end),
                            value: value(index)
                        )
                    }
                }
                let allSamples: [HealthDataType: [HealthSample]] = [
                    .heartRateVariability: samples({ $0 == 0 ? 38 : 50 }, from: -60, to: 0),
                    .restingHeartRate: samples({ $0 == 0 ? 64 : 58 }, from: -60, to: 0),
                    .sleep: samples({ _ in 1 }, from: -5.5 * 3_600, to: 0),
                    .deepSleep: samples({ _ in 1 }, from: -4 * 3_600, to: -3.25 * 3_600),
                    .sleepAwake: samples({ _ in 1 }, from: -2 * 3_600, to: -1.75 * 3_600)
                ]
                let shared: Set<HealthDataType> = [.heartRateVariability, .restingHeartRate, .sleep, .deepSleep, .sleepAwake]
                let health = HealthSamples(allSamples.filter { shared.contains($0.key) })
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
                // The real Health service over a store holding every sample: either the person was never
                // asked, or the app's own switch is off.
                Container.healthService.useProduction()
                let store = MockHealthStore()
                given(store).isHealthDataAvailable.willReturn(true)
                given(store).featureRequestStatus().willReturn(switchedOff ? .unnecessary : .shouldRequest)
                given(store).featureRequestStatus(of: .any).willReturn(switchedOff ? .unnecessary : .shouldRequest)
                given(store).samples(of: .any, in: .any).willProduce { type, _ in health[type] }
                given(store).medications().willReturn([])
                given(store).medicationDoses(in: .any).willReturn([])
                Container.healthServiceStore.register { store }
                Container.healthUsePreference.register {
                    let preference = MockHealthUsePreference()
                    given(preference).isOn.willReturn(!switchedOff)
                    return preference
                }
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
                let units = InsightUnits(
                    pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"),
                    calendar: TrainingSet.gregorianInGMT
                )
                var expected: [[String]] = []
                var actual: [[String]] = []
                var actualHealth: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(EpisodeCard.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    for index in 0 ..< 3 {
                        try await inspection.inspect { view in
                            let card = view.findAll(EpisodeCard.self)[index]
                            try card.find(viewWithAccessibilityIdentifier: "episodeCard").find(ViewType.Button.self).tap()
                        }
                    }
                    try await inspection.inspect { view in
                        let cards = view.findAll(EpisodeCard.self)
                        actualHealth = cards.map { $0.findAll(where: { (try? $0.accessibilityIdentifier()) == "episodeHealth" }).count }.reduce(0, +)
                        for card in cards {
                            let weather = try card.actualView().weather
                            expected.append(
                                [
                                    InsightsCopy.nextDayLine(weather, units: units).text,
                                    InsightsCopy.rarityLine(weather, units: units),
                                    InsightsCopy.episodeHeading(weather.start, units: units),
                                    InsightsCopy.pressureLine(weather, units: units).text,
                                    InsightsCopy.aroundLine(weather, units: units)?.text
                                ].compactMap(\.self).sorted()
                            )
                            actual.append(try card.findAll(ViewType.Text.self).map { try $0.string() }.sorted())
                        }
                    }
                }

                #expect(actualHealth == 0)
                #expect(actual == expected)
            }
        }
    }
}
