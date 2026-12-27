import Announcements
import Afluent
import BarometerService
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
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
// The onboarding on an iPad: each test hosts it with the environment's device name the app's root
// sets there, and a barometer that the device has or hasn't. Each taps Next three times to leave
// what Headfront does, then looks until the next page's buttons are there, as the page reads its
// answer in a task as it opens.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewDeviceTests {
    @Test func onADeviceWithNoBarometerTheLocationFollowsWhatHeadfrontDoesAndSaysWhereThePressureComesFrom() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(false)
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
                let expectedWhy = """
                    This iPad has no barometer, so Headfront gets the air pressure from the \
                    weather for roughly where you are. It keeps only a rough area, never your exact spot.
                    """
                let expectedWithout = """
                    You can say no. Headfront still shows the pressure readings synced from your iPhone, \
                    if you use Headfront there, and you can turn location on later in the Settings app.
                    """
                let expectedHint = "Shows the iPad's question about sharing your location."
                var actualHint: String?

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut.environment(\.deviceName, "iPad")) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedWhy)
                        _ = try view.find(text: expectedWithout)
                        actualHint = try view.find(button: "Allow location").accessibilityHint().string()
                    }
                }

                #expect(actualHint == expectedHint)
                verify(barometerService).authorizationStatus.called(.never)
                verify(barometerService).requestAuthorization().called(.never)
            }
        }
    }

    @Test func onADeviceWithABarometerTheMotionPageFollowsWhatHeadfrontDoesAndNamesTheDevice() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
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
                let expectedMotion = """
                    Your iPad has a barometer that measures the air pressure. iOS counts it as \
                    motion data, so Headfront has to ask before reading it.
                    """
                let expectedMotionHint = "Shows the iPad's question about motion data."
                let expectedWithout = """
                    You can say no. Headfront still reads the pressure from your iPad, and you \
                    can turn location on later in the Settings app.
                    """
                let expectedLocationHint = "Shows the iPad's question about sharing your location."
                var actualMotionHint: String?
                var actualLocationHint: String?

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut.environment(\.deviceName, "iPad")) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow motion access") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedMotion)
                        actualMotionHint = try view.find(button: "Allow motion access").accessibilityHint().string()
                        try view.find(button: "Not now").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow location") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedWithout)
                        actualLocationHint = try view.find(button: "Allow location").accessibilityHint().string()
                    }
                }

                #expect(actualMotionHint == expectedMotionHint)
                #expect(actualLocationHint == expectedLocationHint)
            }
        }
    }

    @Test func onAnIPadTheUsageAnalyticsPageSaysTheNotesStayOnThisIPad() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(false)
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
                let expected = "The notes go from this iPad to PostHog, Sentry and Axiom, the services Headfront uses"
                    + " to see how it's used and what went wrong, with nothing that identifies you. They're never sold."
                var found = false

                let sut = OnboardingView(showing: .everyPage) {}
                try await ViewHosting.host(sut.environment(\.deviceName, "iPad")) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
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
                    try await sut.inspection.inspect { view in
                        found = (try? view.find(text: expected)) != nil
                    }
                }

                #expect(found)
            }
        }
    }
}
