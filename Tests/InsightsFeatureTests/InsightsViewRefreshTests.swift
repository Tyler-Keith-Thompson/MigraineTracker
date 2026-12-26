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

// How a refresh of the insights kept between screens (InsightsModel) ends when it isn't the plain
// case: one started for what held in between never replaces an answer current again, and one that
// fails, or throws a cancellation no one asked for, leaves the insights shown and says it is no longer
// updating. The log is empty and the main kind joint pain, so the answer says how many to log. See
// InsightsViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewRefreshTests {
    // The unit changes and the refresh for it runs long; the unit changes back before it ends, so
    // what shows is current again: the refresh is stopped, "Updating…" goes, and when its read ends
    // anyway, ignoring the cancellation, nothing it worked out replaces what shows.
    @Test func aRefreshForAUnitChangedAndChangedBackNeverReplacesWhatShows() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logReads = Mutex(0)
                let secondAsked = SingleValueSubject<Void>()
                let secondReleased = SingleValueSubject<Void>()
                let secondEnded = Mutex(false)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        let reads = logReads.withLock { count in
                            count += 1
                            return count
                        }
                        if reads == 2 {
                            try? secondAsked.send()
                            // Apart from the refresh's task, so its cancellation doesn't end the wait.
                            await Task.detached { try? await secondReleased.execute() }.value
                            secondEnded.withLock { $0 = true }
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
                let medicationReads = Mutex(0)
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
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
                let expectedUnit = PressureUnit.inchesOfMercury
                var actualUpdatingWhileChanged = false
                var actualUpdatingOnceBack = true
                var actualShown: String?
                var actualUnit: PressureUnit?
                var actualUpdatingAfter = true

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: answer) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                pressureUnit.withLock { $0 = .hectopascals }
                let changed = InsightsView()
                let changedInspection = changed.inspection
                try await ViewHosting.host(changed.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await secondAsked.execute()
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await testClock.advance(by: .seconds(2))
                    try await wait(
                        until: (try? await changedInspection.inspect { view in _ = try view.find(text: updating) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await changedInspection.inspect { view in
                        actualUpdatingWhileChanged = (try? view.find(text: updating)) != nil
                    }
                }
                pressureUnit.withLock { $0 = .inchesOfMercury }
                let back = InsightsView()
                let backInspection = back.inspection
                try await ViewHosting.host(back.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await backInspection.inspect { view in _ = try view.find(text: updating) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await backInspection.inspect { view in
                        actualUpdatingOnceBack = (try? view.find(text: updating)) != nil
                    }
                }
                try secondReleased.send()
                try await wait(until: secondEnded.withLock { $0 }, timeout: .seconds(5))
                // A screen made after the read ended, whose inputs are read once that refresh had its
                // turn to write.
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(until: medicationReads.withLock { $0 } == 4, timeout: .seconds(5))
                    try await inspection.inspect { view in
                        actualShown = try? view.find(text: answer).string()
                    }
                }
                let model = Container.insightsModel()
                if case .insights(_, _, let units) = model.state {
                    actualUnit = units.pressureUnit
                }
                actualUpdatingAfter = model.isUpdating

                #expect(actualUpdatingWhileChanged)
                #expect(!actualUpdatingOnceBack)
                #expect(actualShown == answer)
                #expect(actualUnit == expectedUnit)
                #expect(!actualUpdatingAfter)
                #expect(logReads.withLock { $0 } == 2)
            }
        }
    }

    /// How a refresh over insights already shown fails.
    enum Failure: CaseIterable {
        /// The log can't be read.
        case logError
        /// A read throws a cancellation no one asked for.
        case cancellation
    }

    // The log changes and the refresh for it runs long, then fails: the insights shown stay,
    // "Updating…" goes, and the next screen works them out again, though nothing changed since.
    @Test(arguments: Failure.allCases)
    func aRefreshThatFailsOverInsightsShownKeepsThem(failure: Failure) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let logRevision = Mutex(0)
                let logReads = Mutex(0)
                let secondAsked = SingleValueSubject<Void>()
                let secondReleased = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willProduce { logRevision.withLock { $0 } }
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        let reads = logReads.withLock { count in
                            count += 1
                            return count
                        }
                        if reads == 2 {
                            try? secondAsked.send()
                            try await secondReleased.execute()
                            switch failure {
                            case .logError: throw MigraineLogError.cannotFetch
                            case .cancellation: throw CancellationError()
                            }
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
                let failed = "Your insights can't be shown right now. Try again later."
                let updating = "Updating…"
                let expectedReads = 3
                var actualUpdatingWhileRunning = false
                var actualShown: String?
                var actualShowsFailed = true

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
                    try await secondAsked.execute()
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await testClock.advance(by: .seconds(2))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: updating) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualUpdatingWhileRunning = (try? view.find(text: updating)) != nil
                    }
                    try secondReleased.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: updating) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualShown = try? view.find(text: answer).string()
                        actualShowsFailed = (try? view.find(text: failed)) != nil
                    }
                }
                let next = InsightsView()
                try await ViewHosting.host(next.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(until: logReads.withLock { $0 } == expectedReads, timeout: .seconds(5))
                }

                #expect(actualUpdatingWhileRunning)
                #expect(actualShown == answer)
                #expect(!actualShowsFailed)
                #expect(logReads.withLock { $0 } == expectedReads)
            }
        }
    }

    // A read that throws a cancellation no one asked for, with nothing shown yet, is a failure: the
    // screen says so rather than wait for ever, and the next one reads again.
    @Test func aCancellationNoOneAskedForWithNothingShownShowsTheFailure() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { throw CancellationError() }.eraseToAnyUnitOfWork() }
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
                let answer = "Log 5 episodes of joint pain and Headfront will start looking for patterns."
                var actualFailed: String?
                var actual: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: failed) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await firstInspection.inspect { view in
                        actualFailed = try view.find(text: failed).string()
                    }
                }
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: answer) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(text: answer).string()
                    }
                }

                #expect(actualFailed == failed)
                #expect(actual == answer)
            }
        }
    }

    // The time zone and the region are read as they stand, so the autoupdating calendar's inputs
    // equal those of a fixed calendar of the zone and region the device has now, and a move to another
    // zone or region gives other inputs.
    @Test func theInputsOfTheAutoupdatingCalendarAreTheTimeZoneAndRegionItStandsForNow() throws {
        var fixed = Calendar(identifier: .gregorian)
        fixed.timeZone = try #require(TimeZone(identifier: TimeZone.current.identifier))
        fixed.locale = Locale(identifier: Locale.current.identifier)
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: fixed
        )
        let expected = InsightsInputs(
            logRevision: 1,
            historyRevision: 2,
            hunchRevision: 0,
            hour: hour,
            units: units,
            mainKind: .migraine,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            usesCalendar: true,
            usesHealth: true,
            usesMedications: true
        )

        let actual = InsightsInputs(
            logRevision: 1,
            historyRevision: 2,
            hunchRevision: 0,
            hour: hour,
            units: InsightUnits(
                pressureUnit: .inchesOfMercury,
                temperatureUnit: .fahrenheit,
                locale: Locale(identifier: "en_US"),
                calendar: .autoupdatingCurrent
            ),
            mainKind: .migraine,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            usesCalendar: true,
            usesHealth: true,
            usesMedications: true
        )

        #expect(actual.timeZone == expected.timeZone)
        #expect(actual.region == expected.region)
    }

    /// What a move changes of the calendar the insights are worked out in.
    enum Move: CaseIterable {
        case timeZone, region
    }

    @Test(arguments: Move.allCases)
    func aMoveToAnotherTimeZoneOrRegionGivesOtherInputs(move: Move) throws {
        var before = Calendar(identifier: .gregorian)
        before.timeZone = .gmt
        before.locale = Locale(identifier: "en_GB")
        var after = before
        switch move {
        case .timeZone: after.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        case .region: after.locale = Locale(identifier: "en_US")
        }
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let earlier = InsightsInputs(
            logRevision: 1,
            historyRevision: 2,
            hunchRevision: 0,
            hour: hour,
            units: InsightUnits(
                pressureUnit: .inchesOfMercury,
                temperatureUnit: .fahrenheit,
                locale: Locale(identifier: "en_US"),
                calendar: before
            ),
            mainKind: .migraine,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            usesCalendar: true,
            usesHealth: true,
            usesMedications: true
        )

        let actual = InsightsInputs(
            logRevision: 1,
            historyRevision: 2,
            hunchRevision: 0,
            hour: hour,
            units: InsightUnits(
                pressureUnit: .inchesOfMercury,
                temperatureUnit: .fahrenheit,
                locale: Locale(identifier: "en_US"),
                calendar: after
            ),
            mainKind: .migraine,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            usesCalendar: true,
            usesHealth: true,
            usesMedications: true
        )

        #expect(actual.timeZone != earlier.timeZone || actual.region != earlier.region)
    }
}
