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
// What the screen keeps closed until the person opens it: the method notes behind the button beside
// the short note, the early signs, the notes and the hunches under their counts, and the rest of an
// episode's card. The early looks are InsightsViewTests.swift's: five migraines on every other day of
// the last nine, the pressure 8 hPa lower from midnight to 06:00 on their days and every sixteenth,
// falling slowly every sixteenth between, and a headache long before; the latest three looked at
// together, two rare falls before all three. The screen works the
// insights out after it appears, so each test inspects until what it waits for shows.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewDisclosureTests {
    // The screen opens on one short line; the notes on how it works show only once the button beside
    // it is tapped, and hide again on a second tap.
    @Test func theMethodNotesAreHiddenUntilTheButtonIsTapped() async throws {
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
                // Poor sleep noted before the latest two; a headache logged long before, outside the
                // history, so the person has logged since then.
                let entries = starts.enumerated().map { index, start in
                    MigraineEntry(start: start).replacingTriggers(with: Triggers(index < 2 ? [.poorSleep] : []))
                } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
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
                // The readings have no place, so the forecast is never asked for.
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_006)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedNotes = [
                    "These are patterns, not causes. With few episodes, some can be chance. This isn't medical advice: share it with your doctor.",
                    "Patterns compare each episode's hour with the same hour and weekday 1 to 4 weeks before and after it, leaving out weeks "
                        + "within a day of another episode or before you started logging, so an episode counts once the weeks after it are in.",
                    "Your latest episodes are compared with your ordinary days in the 90 days before them, leaving out days within a day of another "
                        + "episode.",
                    "Each change is the biggest up to 8 hours after the logged time; the low looks a day ahead."
                ]
                var actualBefore: [String]?
                var actualOpen: [String]?
                var actualValue: String?
                var actualAfter: [String]?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Your latest migraines") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualBefore = view.findAll(ViewType.Text.self) { try expectedNotes.contains($0.string()) }.compactMap { try? $0.string() }
                        try view.find(viewWithAccessibilityIdentifier: "methodNotesButton").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actualOpen = try view.find(viewWithAccessibilityIdentifier: "methodNotes").findAll(ViewType.Text.self).map { try $0.string() }
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "methodNotesButton").accessibilityValue().string()
                        try view.find(viewWithAccessibilityIdentifier: "methodNotesButton").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actualAfter = view.findAll(ViewType.Text.self) { try expectedNotes.contains($0.string()) }.compactMap { try? $0.string() }
                    }
                }

                #expect(actualBefore == [])
                #expect(actualOpen == expectedNotes)
                #expect(actualValue == "Shown")
                #expect(actualAfter == [])
            }
        }
    }

    // The early signs, the notes and the hunches each stand closed under a heading with their count,
    // and show what they hold once opened.
    @Test func eachClosedSectionShowsItsCountAndOpensOnWhatItHolds() async throws {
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
                // Poor sleep noted before the latest two; a headache logged long before, outside the
                // history, so the person has logged since then.
                let entries = starts.enumerated().map { index, start in
                    MigraineEntry(start: start).replacingTriggers(with: Triggers(index < 2 ? [.poorSleep] : []))
                } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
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
                // The readings have no place, so the forecast is never asked for.
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_006)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let expectedHeadings = ["Also before them (2)", "What you noted (1)", "Your hunches (1)"]
                let expectedNoted = "Before 2 of your 5 migraines, you noted poor sleep."
                var actualHeadings: [String] = []
                var actualClosed: [Bool] = []
                var actualSigns: Int?
                var actualNoted: String?
                var actualHunches: Int?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedHeadings[2]) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualHeadings = try ["alsoBefore", "noted", "hunches"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).find(ViewType.Text.self).string()
                        }
                        actualClosed = try ["alsoBefore", "noted", "hunches"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string() == "Hidden"
                        }
                        // Closed, nothing of theirs shows: no sign's card, no note, no hunch's card.
                        actualClosed.append(view.findAll(PatternCard.self).isEmpty)
                        actualClosed.append((try? view.find(text: expectedNoted)) == nil)
                        actualClosed.append(view.findAll(HunchCard.self).isEmpty)
                    }
                    // One a visit, as a person opens them one tap at a time.
                    for identifier in ["alsoBefore", "noted", "hunches"] {
                        try await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: identifier).button().tap()
                        }
                    }
                    try await inspection.inspect { view in
                        actualSigns = view.findAll(PatternCard.self).count
                        actualNoted = try view.find(text: expectedNoted).string()
                        actualHunches = view.findAll(HunchCard.self).count
                    }
                }

                #expect(actualHeadings == expectedHeadings)
                #expect(actualClosed == [true, true, true, true, true, true])
                #expect(actualSigns == 2)
                #expect(actualNoted == expectedNoted)
                #expect(actualHunches == 1)
            }
        }
    }

    // A closed card shows its day and two lines of figures, and tells VoiceOver all three as one
    // button; tapped, it shows the next day and, when the change was rare, how rare.
    @Test func anEpisodeCardShowsTheNextDayOnlyOnceTapped() async throws {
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
                // Poor sleep noted before the latest two; a headache logged long before, outside the
                // history, so the person has logged since then.
                let entries = starts.enumerated().map { index, start in
                    MigraineEntry(start: start).replacingTriggers(with: Triggers(index < 2 ? [.poorSleep] : []))
                } + [MigraineEntry(start: now.addingTimeInterval(-400 * 86_400), kind: .headache)]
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
                // The readings have no place, so the forecast is never asked for.
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_006)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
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
                var expectedLabel: String?
                var actualLabel: String?
                var actualValue: String?
                var actualNextDayBefore: Int?
                var actualLinesBefore: Int?
                var actualNextDayAfter: Int?
                var actualValueAfter: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(EpisodeCard.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        let card = try view.find(EpisodeCard.self)
                        let weather = try card.actualView().weather
                        let around = try #require(InsightsCopy.aroundLine(weather, units: units))
                        expectedLabel = [
                            InsightsCopy.episodeHeading(weather.start, units: units),
                            InsightsCopy.pressureLine(weather, units: units).spoken,
                            around.spoken
                        ].joined(separator: ". ")
                        let button = try card.find(viewWithAccessibilityIdentifier: "episodeCard")
                        actualLabel = try button.find(viewWithAccessibilityLabel: expectedLabel ?? "").accessibilityLabel().string()
                        actualValue = try button.accessibilityValue().string()
                        actualNextDayBefore = card.findAll(ViewType.Text.self) { try $0.string().hasPrefix("Next day:") }.count
                        actualLinesBefore = card.findAll(ViewType.Text.self).count
                        try button.find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        let card = try view.find(EpisodeCard.self)
                        actualNextDayAfter = card.findAll(ViewType.Text.self) { try $0.string().hasPrefix("Next day:") }.count
                        actualValueAfter = try card.find(viewWithAccessibilityIdentifier: "episodeCard").accessibilityValue().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(actualLabel?.contains("Around it:") == true)
                #expect(actualValue == "Hidden")
                #expect(actualNextDayBefore == 0)
                // The day, the pressure and the change around it.
                #expect(actualLinesBefore == 3)
                #expect(actualNextDayAfter == 1)
                #expect(actualValueAfter == "Shown")
            }
        }
    }
}
