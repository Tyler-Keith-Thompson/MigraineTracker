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

// What the hunches' section says once a hunch is kept or deleted but the insights can't be worked out
// again, so the cards shown are from before it, on screen and to VoiceOver. See
// InsightsHunchConfirmationTests.swift for how the screen is set up and read.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsHunchOutOfDateTests {
    @Test func aHunchKeptWhenTheInsightsCantBeWorkedOutAgainSaysTheyAreOutOfDate() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let changes = LockIsolated(0)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                // The log answers until a hunch is changed, then fails, so the refresh after it does.
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        if changes.value > 0 { throw MigraineLogError.cannotFetch }
                        return [MigraineEntry]()
                    }.eraseToAnyUnitOfWork()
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
                let expected = "Hunch saved, but the insights here are out of date. Come back to this tab to update them."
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
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchKeptOutOfDate")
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
                        noteWithBuilderOpen = (try? view.find(viewWithAccessibilityIdentifier: "hunchKeptOutOfDate")) != nil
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

    @Test func aHunchDeletedWhenTheInsightsCantBeWorkedOutAgainSaysSoOnItsCardWithNothingLeftToTap() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let changes = LockIsolated(0)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                // The log answers until a hunch is changed, then fails, so the refresh after it does.
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        if changes.value > 0 { throw MigraineLogError.cannotFetch }
                        return [MigraineEntry]()
                    }.eraseToAnyUnitOfWork()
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
                let expected = "Hunch deleted, but the insights here are out of date. Come back to this tab to update them."
                var actualTexts: [String] = []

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchRemovedOutOfDate")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualTexts = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }
                    }
                }

                let noteAt = try #require(actualTexts.firstIndex(of: expected))
                let deletesBefore = actualTexts[..<noteAt].filter { $0 == "Delete" }.count

                // On the second card, whose Edit and Delete are gone.
                #expect(deletesBefore == 1)
                #expect(actualTexts.filter { $0 == "Delete" }.count == 1)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    // The words that it was deleted go with the next action; the card stays until the insights are worked
    // out again, by a later appearance of the tab.
    @Test func aHunchDeletedOverOutOfDateInsightsIsNeverOfferedAgainUntilARefreshWorks() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let changes = LockIsolated(0)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                // The log fails from when a hunch is changed until the test mends it.
                let isMended = LockIsolated(false)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        if changes.value > 0, !isMended.value { throw MigraineLogError.cannotFetch }
                        return [MigraineEntry]()
                    }.eraseToAnyUnitOfWork()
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
                let expectedGone = "Deleted. This card goes once the insights update."
                var actualGone: String?
                var saysDeleted = true
                var offeredWhileOutOfDate = (edits: -1, deletes: -1)
                var offeredOnceUpdated = (edits: -1, deletes: -1)
                var goneOnceUpdated = true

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchRemovedOutOfDate")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "checkAHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        saysDeleted = (try? view.find(viewWithAccessibilityIdentifier: "hunchRemovedOutOfDate")) != nil
                        actualGone = try view.find(viewWithAccessibilityIdentifier: "hunchGone").find(ViewType.Text.self).string()
                        offeredWhileOutOfDate = (
                            view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editHunch" }).count,
                            view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteHunch" }).count
                        )
                    }
                    isMended.setValue(true)
                    let model = Container.insightsModel()
                    let updated = await model.caughtUp(locale: Locale(identifier: "en_US"))
                    #expect(updated)
                    try await inspection.inspect { view in
                        goneOnceUpdated = (try? view.find(viewWithAccessibilityIdentifier: "hunchGone")) != nil
                        offeredOnceUpdated = (
                            view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editHunch" }).count,
                            view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteHunch" }).count
                        )
                    }
                }

                #expect(!saysDeleted)
                #expect(actualGone == expectedGone)
                // The first hunch's, which is still there.
                #expect(offeredWhileOutOfDate == (1, 1))
                #expect(!goneOnceUpdated)
                #expect(offeredOnceUpdated == (1, 1))
                #expect(Container.insightsModel().removedHunches.isEmpty)
            }
        }
    }
}
