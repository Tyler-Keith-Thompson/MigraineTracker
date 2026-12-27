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
// Each test taps Next three times and "Not now" on the motion page to reach the location page,
// which reads its answer in a task as it opens, so the test looks until its buttons are there.
// Every way on from it leads to the last page, on usage analytics, which the test looks for the
// same way; skipping calls the closure the test hands the view, which opens a gate.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewLocationTests {
    @Test func aPersonNotYetAskedIsToldWhyAndThatTheAppWorksWithout() async throws {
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
                let why = """
                    Headfront notes roughly where you are when it reads the air pressure, and gets the \
                    weather for that area. It keeps only a rough area, never your exact spot.
                    """
                let without = """
                    You can say no. Headfront still reads the pressure from your iPhone, and you can turn \
                    location on later in the Settings app.
                    """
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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: why)
                        _ = try view.find(text: without)
                        _ = try view.find(button: "Not now")
                        _ = try view.find(button: "Skip")
                    }
                }

                #expect(finishes == 0)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    @Test(arguments: [LocationAuthorizationStatus.authorizedWhenInUse, .denied])
    func allowAsksForTheLocationThenGoesOnToTheLastPageWhateverTheAnswer(answer: LocationAuthorizationStatus) async throws {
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
                given(locationService).requestWhenInUseAuthorization().willProduce { DeferredTask { answer } }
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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Share how I use Headfront") }) == nil {
                        await Task.yield()
                    }
                }

                #expect(finishes == 0)
                verify(locationService).requestWhenInUseAuthorization().called(.once)
                verify(record).markSeen(.any).called(.never)
            }
        }
    }

    @Test func notNowGoesOnToTheLastPageWithoutAsking() async throws {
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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Share how I use Headfront") }) == nil {
                        await Task.yield()
                    }
                }

                #expect(finishes == 0)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
                verify(record).markSeen(.any).called(.never)
            }
        }
    }

    // As the onboarding shown again from Settings finds it, or a person who answered before the
    // onboarding existed: the answer, and Next instead of the question.
    @Test(arguments: [
        (LocationAuthorizationStatus.authorizedWhenInUse, "You've allowed this."),
        (.denied, "You've said no. To change that, open the Settings app, then Headfront."),
        (.restricted, "You've said no. To change that, open the Settings app, then Headfront.")
    ])
    func aPersonWhoHasAnsweredSeesTheAnswerAndNextWithoutBeingAskedAgain(
        status: LocationAuthorizationStatus,
        expectedAnswer: String
    ) async throws {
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
                given(locationService).authorizationStatus.willReturn(status)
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
                var finishes = 0
                var allowShown: Bool?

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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: expectedAnswer) }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        allowShown = (try? view.find(button: "Allow location")) != nil
                        try view.find(button: "Next").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Share how I use Headfront") }) == nil {
                        await Task.yield()
                    }
                }

                #expect(allowShown == false)
                #expect(finishes == 0)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    @Test func leavingWhileThePersonIsAskedDoesNotFinish() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let answer = SingleValueSubject<LocationAuthorizationStatus>()
                let cancelled = SingleValueSubject<Void>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                given(locationService).requestWhenInUseAuthorization().willProduce {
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
                Container.locationService.register { locationService }
                let finished = SingleValueSubject<Void>()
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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                }
                // The request sends this as it ends, so the page's task, which awaits the request
                // alone, resumes on the one serial executor before this test, which awaits the gate
                // through a task of its own: anything that task does has happened by the checks.
                try await cancelled.execute()

                #expect(finished.isCompleted == false)
                verify(record).markSeen(.any).called(.never)
            }
        }
    }

    // Named apart from the motion suite's twin: ViewHosting keys what it hosts by the test's
    // function name, so two suites running at once with one name would take away each other's view.
    @Test func allowLocationWaitsForTheAnswerWithAllowAndNotNowOffAndSkipOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let answer = SingleValueSubject<LocationAuthorizationStatus>()
                let finished = SingleValueSubject<Void>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                given(locationService).requestWhenInUseAuthorization().willProduce {
                    ask.yield()
                    return DeferredTask { try await answer.execute() }
                }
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
                var allowDisabled: Bool?
                var notNowDisabled: Bool?
                var skipDisabled: Bool?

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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                    try await sut.inspection.inspect { view in
                        allowDisabled = try view.find(button: "Allow location").isDisabled()
                        notNowDisabled = try view.find(button: "Not now").isDisabled()
                        skipDisabled = try view.find(button: "Skip").isDisabled()
                    }
                    try answer.send(.authorizedWhenInUse)
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Share how I use Headfront") }) == nil {
                        await Task.yield()
                    }
                }

                #expect(allowDisabled == true)
                #expect(notNowDisabled == true)
                #expect(skipDisabled == false)
            }
        }
    }

    // Core Location may never answer; Skip is the way out then.
    @Test func skipWhileThePersonIsAskedFinishesOnceAndStopsAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let answer = SingleValueSubject<LocationAuthorizationStatus>()
                let cancelled = SingleValueSubject<Void>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                given(locationService).requestWhenInUseAuthorization().willProduce {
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
                let expected = 1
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
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Skip").tap()
                    }
                    // Skip finishes at once, and the request ends while the page is still shown.
                    try await cancelled.execute()
                }

                #expect(finishes == expected)
                verify(locationService).requestWhenInUseAuthorization().called(.once)
                verify(record).markSeen(.any).called(.once)
            }
        }
    }
}
