import Afluent
import Announcements
import BarometerService
import CalendarService
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import LocalNotificationsModule
import LocationService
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

// "Not now" on the sync page when sync can't be turned off: the page stays, says so and has VoiceOver
// say it, and the person tries again or goes on. See OnboardingViewNewPagesTests.swift for how a page
// is shown alone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewSyncFailureTests {
    @Test func syncThatCouldntBeTurnedOffSaysItIsStillOnAndKeepsThePageUntilThePersonGoesOn() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    Container.analyticsClient.register { MockAnalyticsClient() }
                    Container.barometerService.register { MockBarometerService() }
                    Container.locationService.register { MockLocationService() }
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    Container.calendarService.register { MockCalendarService() }
                    let calls = LockIsolated(0)
                    let deviceSync = MockDeviceSync()
                    given(deviceSync)
                        .status.willReturn(.syncing)
                        .isUntouched.willReturn(true)
                        .setEnabled(.any).willProduce { _ in
                            DeferredTask {
                                let isFirst = calls.withValue { calls in
                                    calls += 1
                                    return calls == 1
                                }
                                if isFirst { throw SyncStateStoreError.cannotWrite }
                                return SyncStatus.off
                            }.eraseToAnyUnitOfWork()
                        }
                    Container.deviceSync.register { deviceSync }
                    Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                    Container.migraineLogStore.register { MockMigraineLogStore() }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.sync]))
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    let announcements = MockAnnouncementService()
                    given(announcements).announce(.any).willReturn()
                    Container.announcementService.register { announcements }
                    let expected = """
                        That didn't work, so sync is still on. Tap Not now to try again, or keep it on and turn it off \
                        later in Settings.
                        """
                    var actual: String?
                    var finishesWhenItFailed = -1
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Keep sync on") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in try view.find(button: "Not now").tap() }
                        while (try? await sut.inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "pageFailure")
                        }) == nil {
                            await Task.yield()
                        }
                        finishesWhenItFailed = finishes
                        try await sut.inspection.inspect { view in
                            actual = try view.find(viewWithAccessibilityIdentifier: "pageFailure").find(ViewType.Text.self).string()
                            try view.find(button: "Keep sync on").tap()
                        }
                        while finishes == 0 {
                            await Task.yield()
                        }
                    }

                    #expect(actual == expected)
                    #expect(finishesWhenItFailed == 0)
                    #expect(finishes == 1)
                    verify(announcements).announce(.value(expected)).called(.once)
                    verify(deviceSync).setEnabled(.value(false)).called(.once)
                    verify(deviceSync).setEnabled(.value(true)).called(.never)
                    verify(record).markSeen(.value([.sync])).called(.once)
                }
            }
            // It never went off.
            let expectedEvents: [SyncSwitched] = []

            let actualEvents = tracked.events(of: SyncSwitched.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test func notNowAgainAfterSyncCouldntBeTurnedOffTurnsItOffAndGoesOn() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    Container.analyticsClient.register { MockAnalyticsClient() }
                    Container.barometerService.register { MockBarometerService() }
                    Container.locationService.register { MockLocationService() }
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    Container.calendarService.register { MockCalendarService() }
                    let calls = LockIsolated(0)
                    let deviceSync = MockDeviceSync()
                    given(deviceSync)
                        .status.willReturn(.syncing)
                        .isUntouched.willReturn(true)
                        .setEnabled(.any).willProduce { _ in
                            DeferredTask {
                                let isFirst = calls.withValue { calls in
                                    calls += 1
                                    return calls == 1
                                }
                                if isFirst { throw SyncStateStoreError.cannotWrite }
                                return SyncStatus.off
                            }.eraseToAnyUnitOfWork()
                        }
                    Container.deviceSync.register { deviceSync }
                    Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                    Container.migraineLogStore.register { MockMigraineLogStore() }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.sync]))
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    let announcements = MockAnnouncementService()
                    given(announcements).announce(.any).willReturn()
                    Container.announcementService.register { announcements }
                    let expected = """
                        That didn't work, so sync is still on. Tap Not now to try again, or keep it on and turn it off \
                        later in Settings.
                        """
                    var actual: String?
                    var finishesWhenItFailed = -1
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Keep sync on") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in try view.find(button: "Not now").tap() }
                        while (try? await sut.inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "pageFailure")
                        }) == nil {
                            await Task.yield()
                        }
                        finishesWhenItFailed = finishes
                        try await sut.inspection.inspect { view in
                            actual = try view.find(viewWithAccessibilityIdentifier: "pageFailure").find(ViewType.Text.self).string()
                            try view.find(button: "Not now").tap()
                        }
                        while finishes == 0 {
                            await Task.yield()
                        }
                    }

                    #expect(actual == expected)
                    #expect(finishesWhenItFailed == 0)
                    #expect(finishes == 1)
                    verify(announcements).announce(.value(expected)).called(.once)
                    verify(deviceSync).setEnabled(.value(false)).called(.exactly(2))
                    verify(deviceSync).setEnabled(.value(true)).called(.never)
                    verify(record).markSeen(.value([.sync])).called(.once)
                }
            }
            let expectedEvents = [SyncSwitched(enabled: false)]

            let actualEvents = tracked.events(of: SyncSwitched.self)
            #expect(actualEvents == expectedEvents)
        }
    }
}
