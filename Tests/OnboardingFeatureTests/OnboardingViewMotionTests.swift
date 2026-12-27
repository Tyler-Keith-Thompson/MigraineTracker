import Announcements
import Afluent
import BarometerService
import ConcurrencyExtras
import DependencyInjection
import LocationService
import CalendarService
import CloudSync
import HealthService
import MigraineLog
import MigraineRiskService
import Mockable
import Onboarding
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
@testable import OnboardingFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// Each test taps Next three times to reach the motion page, which reads its answer in a task as it
// opens, so the test looks until its buttons are there. The location page that follows does the
// same.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewMotionTests {
    @Test func aPersonNotYetAskedIsOfferedAllowAndNotNowAndAskedNothingYet() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                Container.locationService.register { MockLocationService() }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let why = """
                    Your iPhone has a barometer that measures the air pressure. iOS counts it as motion \
                    data, so Headfront has to ask before reading it.
                    """
                let without = """
                    You can say no. Headfront can still use weather data for your area, and you can turn \
                    motion access on later in the Settings app.
                    """

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: why)
                        _ = try view.find(text: without)
                        _ = try view.find(button: "Not now")
                        _ = try view.find(button: "Skip")
                    }
                }

                verify(barometerService).requestAuthorization().called(.never)
            }
        }
    }

    @Test(arguments: [MotionAuthorizationStatus.authorized, .denied])
    func allowAsksTheBarometerThenShowsTheLocationPageWhateverTheAnswer(answer: MotionAuthorizationStatus) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).requestAuthorization().willProduce { DeferredTask { answer } }
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.locationService.register { locationService }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                var finishes = 0

                let sut = OnboardingView(showing: .everyPage) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow motion access").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Your location, roughly")
                    }
                }

                #expect(finishes == 0)
                verify(barometerService).requestAuthorization().called(.once)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    @Test func aDeviceWithNoBarometerStillGoesOnToTheLocationPage() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).requestAuthorization().willProduce {
                    DeferredTask<MotionAuthorizationStatus> { throw BarometerError.unavailable }
                }
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.locationService.register { locationService }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow motion access").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                }

                verify(barometerService).requestAuthorization().called(.once)
            }
        }
    }

    @Test func notNowGoesOnToTheLocationPageWithoutAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.locationService.register { locationService }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                }

                verify(barometerService).requestAuthorization().called(.never)
            }
        }
    }

    // As the onboarding shown again from Settings finds it: the answer, and Next instead of the
    // question.
    @Test(arguments: [
        (MotionAuthorizationStatus.authorized, "You've allowed this."),
        (.denied, "You've said no. To change that, open the Settings app, then Headfront."),
        (.restricted, "You've said no. To change that, open the Settings app, then Headfront.")
    ])
    func aPersonWhoHasAnsweredSeesTheAnswerAndNextWithoutBeingAskedAgain(
        status: MotionAuthorizationStatus,
        expectedAnswer: String
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(status)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.locationService.register { locationService }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                var allowShown: Bool?
                var notNowShown: Bool?

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: expectedAnswer) }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        allowShown = (try? view.find(button: "Allow motion access")) != nil
                        notNowShown = (try? view.find(button: "Not now")) != nil
                        try view.find(button: "Next").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                }

                #expect(allowShown == false)
                #expect(notNowShown == false)
                verify(barometerService).requestAuthorization().called(.never)
            }
        }
    }

    @Test func allowWaitsForTheAnswerWithAllowAndNotNowOffAndSkipOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let answer = SingleValueSubject<MotionAuthorizationStatus>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).requestAuthorization().willProduce {
                    ask.yield()
                    return DeferredTask { try await answer.execute() }
                }
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.locationService.register { locationService }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                var allowDisabled: Bool?
                var notNowDisabled: Bool?
                var skipDisabled: Bool?

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow motion access").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                    try await sut.inspection.inspect { view in
                        allowDisabled = try view.find(button: "Allow motion access").isDisabled()
                        notNowDisabled = try view.find(button: "Not now").isDisabled()
                        skipDisabled = try view.find(button: "Skip").isDisabled()
                    }
                    try answer.send(.authorized)
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                }

                #expect(allowDisabled == true)
                #expect(notNowDisabled == true)
                #expect(skipDisabled == false)
            }
        }
    }

    // Core Motion may never answer; Skip is the way out then.
    @Test func skipWhileThePersonIsAskedFinishesAndStopsAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let answer = SingleValueSubject<MotionAuthorizationStatus>()
                let cancelled = SingleValueSubject<Void>()
                let finished = SingleValueSubject<Void>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).requestAuthorization().willProduce {
                    ask.yield()
                    return DeferredTask {
                        do {
                            return try await answer.execute()
                        } catch {
                            try? cancelled.send()
                            throw error
                        }
                    }
                }
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                Container.locationService.register { locationService }
                let record = MockOnboardingRecord()
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }

                let sut = OnboardingView(showing: .everyPage) { try? finished.send() }
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow motion access").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Skip").tap()
                    }
                    try await finished.execute()
                    try await cancelled.execute()
                }

                verify(barometerService).requestAuthorization().called(.once)
                verify(record).markSeen(.any).called(.once)
                verify(locationService).authorizationStatus.called(.never)
            }
        }
    }

    @Test func leavingWhileThePersonIsAskedStopsAskingAndGoesNowhere() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let answer = SingleValueSubject<MotionAuthorizationStatus>()
                let cancelled = SingleValueSubject<Void>()
                let finished = SingleValueSubject<Void>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).requestAuthorization().willProduce {
                    DeferredTask {
                        // Said once the request runs, not as it's made: the unit of work runs in a
                        // task of its own, and leaving before that task starts cancels it before
                        // the question is asked at all.
                        ask.yield()
                        do {
                            return try await answer.execute()
                        } catch {
                            try? cancelled.send()
                            throw error
                        }
                    }
                }
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                Container.locationService.register { locationService }
                let record = MockOnboardingRecord()
                given(record).markSeen(.any).willProduce { _ in try? finished.send() }
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }

                let sut = OnboardingView(showing: .everyPage) { try? finished.send() }
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow motion access").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                }
                // The request sends this as it ends, so the page's task, which awaits the request
                // alone, resumes on the one serial executor before this test, which awaits the gate
                // through a task of its own: anything that task does has happened by the checks.
                try await cancelled.execute()

                #expect(finished.isCompleted == false)
                verify(barometerService).requestAuthorization().called(.once)
                verify(locationService).authorizationStatus.called(.never)
            }
        }
    }
}
