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
import LocalNotificationsModule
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

// What the hunches' section says once a hunch is kept or deleted, or isn't, on screen where the person
// did it and to VoiceOver, and that the next action needs nothing tapped first. See
// InsightsViewHunchTests.swift for withMainSerialExecutor and for how the screen is set up. Where a
// note stands is read from the order of the screen's texts: each card ends with its Delete.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsHunchConfirmationTests {
    @Test func keepingAHunchSaysSoInItsCardUntilTheNextAction() async throws {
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let first = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let second = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: 80)
                ])
                let kept = LockIsolated([Hunch]([first, second]))
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { hunch in
                        DeferredTask {
                            kept.withValue { hunches in
                                if let place = hunches.firstIndex(where: { $0.id == hunch.id }) {
                                    hunches[place] = hunch
                                } else {
                                    hunches.append(hunch)
                                }
                            }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { id in
                        DeferredTask {
                            kept.withValue { $0.removeAll { $0.id == id } }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Hunch saved"
                var actualTexts: [String] = []
                var noteWithBuilderOpen = true
                var builderOpen = false

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editHunch" })[0].tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchKept")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualTexts = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "checkAHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        builderOpen = (try? view.find(viewWithAccessibilityIdentifier: "hunchBuilder")) != nil
                        noteWithBuilderOpen = (try? view.find(viewWithAccessibilityIdentifier: "hunchKept")) != nil
                    }
                }

                let noteAt = try #require(actualTexts.firstIndex(of: expected))
                let deletesBefore = actualTexts[..<noteAt].filter { $0 == "Delete" }.count

                // In the first card, over its Edit and Delete.
                #expect(actualTexts.filter { $0 == expected }.count == 1)
                #expect(deletesBefore == 0)
                #expect(builderOpen)
                #expect(!noteWithBuilderOpen)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func aHunchTheStoreCantKeepSaysSoToVoiceOverTooAndLeavesTheBuilderOpen() async throws {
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let first = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let kept = LockIsolated([Hunch]([first]))
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { _ in
                        DeferredTask { throw HunchStoreError.cannotSave }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { id in
                        DeferredTask {
                            kept.withValue { $0.removeAll { $0.id == id } }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "That wasn't saved. Try again."
                var actual: String?
                var builderOpen = false
                var noteShown = true

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editHunch" })[0].tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchProblem")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "hunchProblem").text().string()
                        builderOpen = (try? view.find(viewWithAccessibilityIdentifier: "hunchBuilder")) != nil
                        noteShown = (try? view.find(viewWithAccessibilityIdentifier: "hunchKept")) != nil
                    }
                }

                #expect(actual == expected)
                #expect(builderOpen)
                #expect(!noteShown)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    // The second of two, so the note follows the first card; then the first, whose note stands before
    // every card and over the sentence for none.
    @Test func deletingAHunchSaysSoWhereItsCardWasUntilTheNextAction() async throws {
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let first = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let second = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: 80)
                ])
                let kept = LockIsolated([Hunch]([first, second]))
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { hunch in
                        DeferredTask {
                            kept.withValue { hunches in
                                if let place = hunches.firstIndex(where: { $0.id == hunch.id }) {
                                    hunches[place] = hunch
                                } else {
                                    hunches.append(hunch)
                                }
                            }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { id in
                        DeferredTask {
                            kept.withValue { $0.removeAll { $0.id == id } }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Hunch deleted"
                var actualTexts: [String] = []
                var noteWhileAsking = true
                var actualAfterLast: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteHunch" })[1].tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "confirmDeleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchRemoved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualTexts = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }
                    }
                    try await inspection.inspect { view in
                        try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteHunch" })[0].tap()
                    }
                    try await inspection.inspect { view in
                        noteWhileAsking = (try? view.find(viewWithAccessibilityIdentifier: "hunchRemoved")) != nil
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "confirmDeleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchRemoved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualAfterLast = try view.find(viewWithAccessibilityIdentifier: "hunchRemoved").find(ViewType.Text.self).string()
                    }
                }

                let noteAt = try #require(actualTexts.firstIndex(of: expected))
                let deletesBefore = actualTexts[..<noteAt].filter { $0 == "Delete" }.count

                #expect(deletesBefore == 1)
                #expect(!noteWhileAsking)
                #expect(actualAfterLast == expected)
                #expect(kept.value.isEmpty)
                verify(announcements).announce(.value(expected)).called(.exactly(2))
            }
        }
    }

    @Test func aHunchTheStoreCantDeleteSaysSoToVoiceOverTooAndKeepsItsCard() async throws {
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let first = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let kept = LockIsolated([Hunch]([first]))
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { hunch in
                        DeferredTask {
                            kept.withValue { hunches in
                                if let place = hunches.firstIndex(where: { $0.id == hunch.id }) {
                                    hunches[place] = hunch
                                } else {
                                    hunches.append(hunch)
                                }
                            }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in
                        DeferredTask { throw HunchStoreError.cannotSave }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "That wasn't deleted. Try again."
                var actual: String?
                var failureWithBuilderOpen = true

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "deleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "confirmDeleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchNotRemoved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "hunchNotRemoved").find(ViewType.Text.self).string()
                        try view.find(viewWithAccessibilityIdentifier: "editHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        failureWithBuilderOpen = (try? view.find(viewWithAccessibilityIdentifier: "hunchNotRemoved")) != nil
                    }
                }

                #expect(actual == expected)
                #expect(!failureWithBuilderOpen)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func aThresholdThatIsntANumberIsAnnounced() async throws {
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let kept = LockIsolated([Hunch]())
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { hunch in
                        DeferredTask {
                            kept.withValue { hunches in
                                if let place = hunches.firstIndex(where: { $0.id == hunch.id }) {
                                    hunches[place] = hunch
                                } else {
                                    hunches.append(hunch)
                                }
                            }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { id in
                        DeferredTask {
                            kept.withValue { $0.removeAll { $0.id == id } }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Condition 1 needs a number."
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "checkAHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "threshold1").textField().setInput("low")
                        try view.find(viewWithAccessibilityIdentifier: "saveHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "hunchProblem").text().string()
                    }
                }

                #expect(actual == expected)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }
}
