import Afluent
import BarometerService
import ConcurrencyExtras
import DependencyInjection
import Foundation
import LocationService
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
// Each test taps Next three times, then "Not now" on the motion and location pages, to reach the
// last page, on usage analytics, which shows once the location's answer has been read, so the test
// looks until its buttons are there. The client is the real one, over a defaults suite of the
// test's own (named after it and unique to the run) and a mocked destination, so each test reads
// the choice it keeps. The tracker records whatever the view tracks; the client's consent is what
// keeps an event from being recorded while usage analytics is off (UsageAnalyticsTests).
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewAnalyticsTests {
    @Test func aPersonNotYetAskedIsToldWhatIsNotedAndWhatNeverIsWithShareAndNotNowAlike() async throws {
        let suiteName = "OnboardingViewAnalyticsTests.notAsked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let destination = MockAnalyticsDestination()
                given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                Container.analyticsDefaults.register { defaults }
                Container.analyticsDestination.register { destination }
                Container.analyticsServerDestination.useProduction()
                Container.analyticsRecordStore.register { nil }
                Container.analyticsClient.useProduction()
                let analytics = Container.analyticsClient()
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.notDetermined)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.locationService.register { locationService }
                Container.onboardingRecord.register { MockOnboardingRecord() }
                let noted = """
                    If you turn this on, Headfront notes how you use it: which screens you open, whether \
                    you finish this introduction, the units you pick, and whether you turn on sync. When \
                    something breaks, it also notes what went wrong.
                    """
                let never = """
                    It never notes your migraines or other pain, what came before them, the air pressure, \
                    your location, your Health data or your risk.
                    """
                let offUnlessOn = "It's off unless you turn it on, and you can turn it off in Settings."
                var finishes = 0
                var shareHint: String?
                var notNowHint: String?

                let sut = OnboardingView { finishes += 1 }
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
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Help improve Headfront")
                        _ = try view.find(text: noted)
                        _ = try view.find(text: never)
                        _ = try view.find(text: offUnlessOn)
                        _ = try view.find(button: "Skip")
                        shareHint = try view.find(button: "Share how I use Headfront").accessibilityHint().string()
                        notNowHint = try view.find(button: "Not now").accessibilityHint().string()
                    }
                }
                let actualGranted = analytics.isGranted
                await analytics.finish()

                #expect(shareHint == "Turns on notes of how you use Headfront.")
                #expect(notNowHint == "Leaves it off.")
                #expect(finishes == 0)
                #expect(actualGranted == false)
            }
        }
    }

    @Test func shareTurnsUsageAnalyticsOnThenFinishesAndTracksTheFinish() async throws {
        let suiteName = "OnboardingViewAnalyticsTests.share.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let destination = MockAnalyticsDestination()
                    given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                    Container.analyticsDefaults.register { defaults }
                    Container.analyticsDestination.register { destination }
                    Container.analyticsServerDestination.useProduction()
                    Container.analyticsRecordStore.register { nil }
                    Container.analyticsClient.useProduction()
                    let analytics = Container.analyticsClient()
                    let barometerService = MockBarometerService()
                    given(barometerService).authorizationStatus.willReturn(.notDetermined)
                    given(barometerService).isAvailable.willReturn(true)
                    Container.barometerService.register { barometerService }
                    let locationService = MockLocationService()
                    given(locationService).authorizationStatus.willReturn(.notDetermined)
                    Container.locationService.register { locationService }
                    let record = MockOnboardingRecord()
                    given(record).markFinished().willReturn()
                    Container.onboardingRecord.register { record }
                    let expectedFinishes = 1
                    var finishes = 0

                    let sut = OnboardingView { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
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
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Share how I use Headfront").tap()
                        }
                    }
                    let actualGranted = analytics.isGranted
                    await analytics.finish()

                    #expect(finishes == expectedFinishes)
                    #expect(actualGranted == true)
                    verify(record).markFinished().called(.once)
                }
            }
            let expectedEvents = [OnboardingEnded(outcome: .finished)]

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test func notNowLeavesUsageAnalyticsOffAndFinishes() async throws {
        let suiteName = "OnboardingViewAnalyticsTests.notNow.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let destination = MockAnalyticsDestination()
                    given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                    Container.analyticsDefaults.register { defaults }
                    Container.analyticsDestination.register { destination }
                    Container.analyticsServerDestination.useProduction()
                    Container.analyticsRecordStore.register { nil }
                    Container.analyticsClient.useProduction()
                    let analytics = Container.analyticsClient()
                    let barometerService = MockBarometerService()
                    given(barometerService).authorizationStatus.willReturn(.notDetermined)
                    given(barometerService).isAvailable.willReturn(true)
                    Container.barometerService.register { barometerService }
                    let locationService = MockLocationService()
                    given(locationService).authorizationStatus.willReturn(.notDetermined)
                    Container.locationService.register { locationService }
                    let record = MockOnboardingRecord()
                    given(record).markFinished().willReturn()
                    Container.onboardingRecord.register { record }
                    let expectedFinishes = 1
                    var finishes = 0

                    let sut = OnboardingView { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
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
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Not now").tap()
                        }
                    }
                    let actualGranted = analytics.isGranted
                    await analytics.finish()

                    #expect(finishes == expectedFinishes)
                    #expect(actualGranted == false)
                    verify(record).markFinished().called(.once)
                }
            }
            let expectedEvents = [OnboardingEnded(outcome: .finished)]

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    // As the onboarding shown again from Settings finds it once the person opted in: that it's on,
    // and Done in place of the question.
    @Test func aPersonWhoOptedInSeesItIsOnAndDoneWithoutBeingAskedAgain() async throws {
        let suiteName = "OnboardingViewAnalyticsTests.optedIn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withMainSerialExecutor {
            try await withTestContainer {
                let destination = MockAnalyticsDestination()
                given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                Container.analyticsDefaults.register { defaults }
                Container.analyticsDestination.register { destination }
                Container.analyticsServerDestination.useProduction()
                Container.analyticsRecordStore.register { nil }
                Container.analyticsClient.useProduction()
                let analytics = Container.analyticsClient()
                let barometerService = MockBarometerService()
                given(barometerService).authorizationStatus.willReturn(.authorized)
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.authorizedWhenInUse)
                Container.locationService.register { locationService }
                let record = MockOnboardingRecord()
                given(record).markFinished().willReturn()
                Container.onboardingRecord.register { record }
                let expectedFinishes = 1
                var finishes = 0
                var shareShown: Bool?

                let sut = OnboardingView { finishes += 1 }
                try await ViewHosting.host(sut) {
                    for _ in 0 ..< 3 {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Next").tap()
                        }
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: "You've allowed this.") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Next").tap()
                    }
                    // The location page reads its answer as it opens, showing only Skip until then.
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: "You've allowed this.") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Next").tap()
                    }
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Done") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "You've turned this on. To turn it off, open Settings in Headfront.")
                        shareShown = (try? view.find(button: "Share how I use Headfront")) != nil
                        try view.find(button: "Done").tap()
                    }
                }
                let actualGranted = analytics.isGranted
                await analytics.finish()

                #expect(shareShown == false)
                #expect(finishes == expectedFinishes)
                #expect(actualGranted == true)
            }
        }
    }
}
