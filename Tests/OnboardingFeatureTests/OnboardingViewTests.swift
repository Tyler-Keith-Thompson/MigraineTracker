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
import SwiftUITracking
import Testing
import TrackerTesting
import UsageAnalytics
import ViewInspector
@testable import OnboardingFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// A page is told apart by its title. A permission page reads its answer in a task as it opens, so a
// test waiting for its buttons looks until they are there.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewTests {
    @Test func theFirstPageSaysWeatherIsACommonTriggerAndOffersNextSourcesAndSkip() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                let record = MockOnboardingRecord()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let title = "Weather is a common migraine trigger"
                let figures = """
                    About half of people with migraine name weather as a trigger. In a study of 1,207 people \
                    with migraine, 53% did (Kelman 2007).
                    """
                let belief = """
                    In another study, 62% of people believed weather affected their headaches. When their \
                    headache diaries were checked against weather records, 51% were (Prince 2004).
                    """
                var finishes = 0

                let sut = OnboardingView(showing: .everyPage) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: title)
                        _ = try view.find(text: figures)
                        _ = try view.find(text: belief)
                        _ = try view.find(button: "Next")
                        _ = try view.find(button: "Sources")
                        _ = try view.find(button: "Skip")
                    }
                }

                #expect(finishes == 0)
                verify(record).markSeen(.any).called(.never)
            }
        }
    }

    @Test func nextGoesThroughTheExplainingPagesInOrderToMotionAccess() async throws {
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
                let titles = [
                    "Weather is a common migraine trigger",
                    "Falling pressure, and it differs for each person",
                    "What Headfront does",
                    "Motion access, for the barometer"
                ]
                let expected = titles
                var actual = [String]()

                func shown<V>(in view: InspectableView<V>) -> String {
                    titles.filter { (try? view.find(text: $0)) != nil }.joined(separator: ", ")
                }

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            actual.append(shown(in: view))
                            try view.find(button: "Next").tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        actual.append(shown(in: view))
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func thePressurePageSaysTheEffectDiffersForEachPersonAndCitesItsStudies() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let small = """
                    Small studies found attacks came more often when the air pressure fell by about 5 to \
                    10 hPa (Kimoto 2011, Okuma 2015).
                    """
                let large = """
                    Larger diary studies, and a review of many studies, find the effect small overall and \
                    different from person to person (Zebenholzer 2011, Li 2025).
                    """
                let yours = "That's why Headfront learns your own pattern."

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Next").tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: small)
                        _ = try view.find(text: large)
                        _ = try view.find(text: yours)
                        _ = try view.find(button: "Sources")
                        _ = try view.find(button: "Skip")
                    }
                }
            }
        }
    }

    @Test func theWhatHeadfrontDoesPageSaysItIsNotMedicalAdviceAndHasNoSources() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let advice = "Headfront isn't medical advice and doesn't replace a doctor."
                var sourcesShown: Bool?

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 2 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "What Headfront does")
                        _ = try view.find(text: advice)
                        _ = try view.find(button: "Skip")
                        sourcesShown = (try? view.find(button: "Sources")) != nil
                    }
                }

                #expect(sourcesShown == false)
            }
        }
    }

    // Pages 0 to 2 explain; 3 asks for motion access, 4 for the location, neither yet answered,
    // and 5 whether the person will share how they use the app. Skip on each keeps every page
    // seen before it finishes, tracks that the person skipped, asks for nothing and leaves usage
    // analytics off. The tracker records whatever is tracked; the client's consent is what keeps
    // it from being recorded while off (UsageAnalyticsTests).
    @Test(arguments: 0 ... 5)
    func skipOnAnyPageKeepsTheRecordThenFinishes(page: Int) async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                    var marks = 0
                    let record = MockOnboardingRecord()
                    given(record).markSeen(.any).willProduce { _ in marks += 1 }
                    Container.onboardingRecord.register { record }
                    Container.announcementService.useProduction()
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    Container.calendarService.register { MockCalendarService() }
                    Container.deviceSync.register { MockDeviceSync() }
                    Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                    Container.migraineLogStore.register { MockMigraineLogStore() }
                    let expectedMarksAtFinish = [1]
                    var marksAtFinish = [Int]()

                    let sut = OnboardingView(showing: .everyPage) { marksAtFinish.append(marks) }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        for _ in 0 ..< min(page, 3) {
                            try await sut.inspection.inspect { view in
                                try view.find(button: "Next").tap()
                            }
                        }
                        if page >= 3 {
                            while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                                await Task.yield()
                            }
                        }
                        if page >= 4 {
                            try await sut.inspection.inspect { view in
                                try view.find(button: "Not now").tap()
                            }
                            while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                                await Task.yield()
                            }
                        }
                        if page == 5 {
                            try await sut.inspection.inspect { view in
                                try view.find(button: "Not now").tap()
                            }
                            while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Share how I use Headfront") }) == nil {
                                await Task.yield()
                            }
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Skip").tap()
                        }
                    }

                    #expect(marksAtFinish == expectedMarksAtFinish)
                    verify(barometerService).requestAuthorization().called(.never)
                    verify(locationService).requestWhenInUseAuthorization().called(.never)
                    verify(analytics).setGranted(.any).called(.never)
                    // Every page, those after the one skipped included.
                    verify(record).markSeen(.value(Set(OnboardingPage.allCases))).called(.once)
                }
            }
            let expectedEvents = [OnboardingEnded(outcome: .skipped, pageCount: 12)]

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test(arguments: [0, 1])
    func sourcesListEveryStudyWithItsLinkAndBackReturnsToThePage(page: Int) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                Container.announcementService.useProduction()
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let titles = ["Weather is a common migraine trigger", "Falling pressure, and it differs for each person"]
                let expectedTitle = titles[page]
                let expectedReferences = Citation.all.map(\.reference)
                let expectedLinks = Citation.all.map(\.link)
                let expectedLabels = Citation.all.map { "Open \($0.shortName)" }
                var actualLinks = [URL]()
                var actualLabels = [String]()
                var titleWithSources: Bool?
                var titleAfterBack: Bool?

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< page {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Sources").tap()
                    }
                    try await sut.inspection.inspect { view in
                        for reference in expectedReferences {
                            _ = try view.find(text: reference)
                        }
                        for link in view.findAll(ViewType.Link.self) {
                            actualLinks.append(try link.url())
                            actualLabels.append(try link.accessibilityLabel().string())
                        }
                        titleWithSources = (try? view.find(text: expectedTitle)) != nil
                        try view.find(button: "Back").tap()
                    }
                    try await sut.inspection.inspect { view in
                        titleAfterBack = (try? view.find(text: expectedTitle)) != nil
                    }
                }

                #expect(actualLinks == expectedLinks)
                #expect(actualLabels == expectedLabels)
                #expect(titleWithSources == false)
                #expect(titleAfterBack == true)
            }
        }
    }
}
