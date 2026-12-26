import Afluent
import AfluentTesting
import Announcements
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

// The app's own switches for the calendar, the Health data and the medications, through the real
// calendar and Health services over stores the person shares everything from: with every switch off,
// the insights read no event, no Health sample and no dose. The log is empty and the main kind joint
// pain, so the answer says how many to log. See InsightsViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewDataUseTests {
    @Test func withEverySwitchOffTheInsightsReadNothingOfTheCalendarHealthOrTheMedications() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                Container.calendarService.useProduction()
                let events = MockCalendarEventStore()
                given(events).access.willReturn(.allowed)
                given(events).events(in: .any).willReturn([])
                Container.calendarEventStore.register { events }
                Container.healthService.useProduction()
                let health = MockHealthStore()
                given(health).isHealthDataAvailable.willReturn(true)
                given(health).featureRequestStatus().willReturn(.unnecessary)
                given(health).featureRequestStatus(of: .any).willReturn(.unnecessary)
                given(health).samples(of: .any, in: .any).willReturn([])
                given(health).medications().willReturn([MedicationConceptIdentifier("propranolol")])
                given(health).medicationDoses(in: .any).willReturn([])
                Container.healthServiceStore.register { health }
                let calendarOff = MockCalendarUsePreference()
                given(calendarOff).isOn.willReturn(false)
                Container.calendarUsePreference.register { calendarOff }
                let healthOff = MockHealthUsePreference()
                given(healthOff).isOn.willReturn(false)
                Container.healthUsePreference.register { healthOff }
                let medicationsOff = MockMedicationUsePreference()
                given(medicationsOff).isOn.willReturn(false)
                Container.medicationUsePreference.register { medicationsOff }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.summaryWriter.register { MockSummaryWriter() }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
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
                    try await inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(events).events(in: .any).called(.never)
                verify(health).samples(of: .any, in: .any).called(.never)
                verify(health).medicationDoses(in: .any).called(.never)
            }
        }
    }
}
