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
import Synchronization
import Testing
import TrainingSetModule
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// The insights kept between screens (InsightsModel): a screen made again with nothing changed shows
// the last answer at once and reads nothing; a change of what they are worked out from shows the last
// answer while they are worked out again; "Updating…" shows only once that takes two seconds on the
// insights clock. The log is empty and the main kind joint pain, so the answer says how many to log;
// each store counts its reads, and its revision is steered by the test. See InsightsViewTests.swift
// for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewKeptTests {
    @Test func aScreenMadeAgainWithNothingChangedShowsTheLastAnswerAtOnceAndReadsNothing() async throws {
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
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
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
                let loading = "Looking for patterns…"
                var actual: String?
                var actualShowsLoading = true

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = InsightsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    // The access is the last of the inputs read, so the second screen has compared them.
                    try await wait(until: medicationReads.withLock { $0 } == 2, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                        actualShowsLoading = (try? view.find(text: loading)) != nil
                    }
                }

                #expect(actual == expected)
                #expect(!actualShowsLoading)
                verify(migraineLog).entries(in: .any).called(.once)
                verify(historyStore).entries(in: .any).called(.once)
                verify(calendarService).load(in: .any, calendar: .any).called(.once)
                verify(healthService).healthSamples(in: .any).called(.once)
            }
        }
    }

    /// Each of what the insights are worked out from, changed between two screens.
    enum Change: CaseIterable {
        case logRevision, historyRevision, hour, calendarAccess, healthAccess, medicationAccess, pressureUnit
        case calendarUse, healthUse, medicationUse
    }

    @Test(arguments: Change.allCases)
    func aChangeShowsTheLastAnswerAtOnceAndWorksTheInsightsOutAgain(change: Change) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Mutex(Date(timeIntervalSince1970: 1_797_349_920))
                let clock = MockWallClock()
                given(clock).now.willProduce { now.withLock { $0 } }
                Container.migraineLogClock.register { clock }
                let logRevision = Mutex(0)
                let logReads = Mutex(0)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willProduce { logRevision.withLock { $0 } }
                // The second read holds an entry, whatever changed, so the refresh's answer differs from
                // the first and shows once the refresh has ended.
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        let reads = logReads.withLock { count in
                            count += 1
                            return count
                        }
                        return reads == 1 ? [] : [MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_920 - 3 * 86_400))]
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(nil))
                Container.mainPainKindPreference.register { mainKind }
                let historyRevision = Mutex(0)
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willProduce { historyRevision.withLock { $0 } }
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarAccess = Mutex(CalendarAccess.notDetermined)
                let calendarService = MockCalendarService()
                given(calendarService).access.willProduce { calendarAccess.withLock { $0 } }
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthAccess = Mutex(HealthFeatureAccess.notRequested)
                let medicationAccess = Mutex(MedicationAccess.noneShared)
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { healthAccess.withLock { $0 } }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { medicationAccess.withLock { $0 } }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let pressureUnit = Mutex(PressureUnit.inchesOfMercury)
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willProduce { pressureUnit.withLock { $0 } }
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.summaryWriter.register { MockSummaryWriter() }
                Container.announcementService.useProduction()
                Container.insightsModel.useProduction()
                let usesCalendar = Mutex(true)
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse).isOn.willProduce { usesCalendar.withLock { $0 } }
                Container.calendarUsePreference.register { calendarUse }
                let usesHealth = Mutex(true)
                let healthUse = MockHealthUsePreference()
                given(healthUse).isOn.willProduce { usesHealth.withLock { $0 } }
                Container.healthUsePreference.register { healthUse }
                let usesMedications = Mutex(true)
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse).isOn.willProduce { usesMedications.withLock { $0 } }
                Container.medicationUsePreference.register { medicationUse }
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
                let expectedReads = 2
                var actualAtOnce: String?
                var actualAfter: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                switch change {
                case .logRevision: logRevision.withLock { $0 += 1 }
                case .historyRevision: historyRevision.withLock { $0 += 1 }
                case .hour: now.withLock { $0 = $0.addingTimeInterval(3_600) }
                case .calendarAccess: calendarAccess.withLock { $0 = .allowed }
                case .healthAccess: healthAccess.withLock { $0 = .requested }
                case .medicationAccess: medicationAccess.withLock { $0 = .shared(count: 1) }
                case .pressureUnit: pressureUnit.withLock { $0 = .hectopascals }
                case .calendarUse: usesCalendar.withLock { $0 = false }
                case .healthUse: usesHealth.withLock { $0 = false }
                case .medicationUse: usesMedications.withLock { $0 = false }
                }
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        actualAtOnce = try view.find(text: expected).string()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualAfter = try? view.find(text: expected).string()
                    }
                }

                #expect(actualAtOnce == expected)
                #expect(actualAfter == nil)
                #expect(logReads.withLock { $0 } == expectedReads)
            }
        }
    }

    // An entry logged meanwhile: the screen made next shows the last answer until the new one, which
    // knows of the entry, replaces it.
    @Test func anEntryLoggedMeanwhileReplacesTheLastAnswerOnceWorkedOut() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let logged = Mutex([MigraineEntry]())
                let logRevision = Mutex(0)
                let secondRead = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willProduce { logRevision.withLock { $0 } }
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        let entries = logged.withLock { $0 }
                        if !entries.isEmpty { try await secondRead.execute() }
                        return entries
                    }.eraseToAnyUnitOfWork()
                }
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
                Container.summaryWriter.register { MockSummaryWriter() }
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
                let unlogged = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                var actualAtOnce: String?
                var actualAfter: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: unlogged) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                logged.withLock { $0 = [MigraineEntry(start: now.addingTimeInterval(-3 * 86_400))] }
                logRevision.withLock { $0 += 1 }
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        actualAtOnce = try? view.find(text: unlogged).string()
                    }
                    try secondRead.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: unlogged) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualAfter = try? view.find(text: unlogged).string()
                    }
                }

                #expect(actualAtOnce == unlogged)
                #expect(actualAfter == nil)
            }
        }
    }

    // "Updating…" waits two seconds on the insights clock, over an answer already shown, and goes
    // once the new one shows.
    @Test func updatingShowsOnlyOnceARefreshRunsPastTwoSeconds() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logRevision = Mutex(0)
                let refreshAsked = SingleValueSubject<Void>()
                let refreshAnswer = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willProduce { logRevision.withLock { $0 } }
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        if logRevision.withLock({ $0 }) > 0 {
                            try? refreshAsked.send()
                            try await refreshAnswer.execute()
                        }
                        return [MigraineEntry]()
                    }.eraseToAnyUnitOfWork()
                }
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
                Container.summaryWriter.register { MockSummaryWriter() }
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let answer = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                let updating = "Updating…"
                var actualBefore = true
                var actualAt: String?
                var actualAfter = true

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: answer) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                logRevision.withLock { $0 += 1 }
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await refreshAsked.execute()
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await testClock.advance(by: .milliseconds(1_999))
                    try await inspection.inspect { view in
                        actualBefore = (try? view.find(text: updating)) != nil
                    }
                    await testClock.advance(by: .milliseconds(1))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: updating) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualAt = try view.find(viewWithAccessibilityIdentifier: "insightsUpdating").find(ViewType.Text.self).string()
                    }
                    try refreshAnswer.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: updating) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualAfter = (try? view.find(text: updating)) != nil
                    }
                }

                #expect(!actualBefore)
                #expect(actualAt == updating)
                #expect(!actualAfter)
            }
        }
    }

    // A screen that couldn't read the log says so, and the next one reads again, though nothing changed.
    @Test func anAnswerThatFailedIsWorkedOutAgainByTheNextScreen() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork() }
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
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
                Container.summaryWriter.register { MockSummaryWriter() }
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
                let failed = "Your insights can't be shown right now. Try again later."
                let expected = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                var actual: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: failed) }) != nil,
                        timeout: .seconds(5)
                    )
                }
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
                verify(migraineLog).entries(in: .any).called(.exactly(2))
            }
        }
    }
}
