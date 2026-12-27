import Announcements
import Afluent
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

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// Each test shows one of the pages added after the first onboarding as the only page the person
// hasn't seen, so it is the first and the last: its answer finishes the onboarding. The page reads
// where it stands as it opens, so each test looks until its buttons are there.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewNewPagesTests {
    @Test func theNotificationsPageSaysWhyAndAllowAsksThroughTheRiskServiceThenGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                let riskService = MockMigraineRiskService()
                given(riskService)
                    .notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                    .requestNotificationPermission().willProduce { DeferredTask { NotificationPermission.allowed }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.notifications]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                let why = """
                    When your risk turns high, Headfront asks whether you're having a migraine. Each \
                    answer helps it learn your own pattern.
                    """
                var allowHint: String?
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Allow notifications") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Notifications when your risk is high")
                        _ = try view.find(text: why)
                        _ = try view.find(button: "Not now")
                        allowHint = try view.find(button: "Allow notifications").accessibilityHint().string()
                        try view.find(button: "Allow notifications").tap()
                    }
                    while finishes == 0 {
                        await Task.yield()
                    }
                }

                #expect(allowHint == "Shows the iPhone's question about notifications.")
                #expect(finishes == 1)
                verify(riskService).requestNotificationPermission().called(.once)
                verify(record).markSeen(.value([.notifications])).called(.once)
            }
        }
    }

    @Test func theHealthPageSaysWhatItReadsAndAllowAsksForTheFeatureAuthorizationThenGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.migraineRiskService.register { MockMigraineRiskService() }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .requestFeatureAuthorization().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.health]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                let why = """
                    Headfront can learn whether your sleep, heart, activity, cycle and mood come before your \
                    pain. It reads them from the Health app on this iPhone and keeps nothing.
                    """
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Use your Health data for predictions") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Your Health data, for predictions")
                        _ = try view.find(text: why)
                        try view.find(button: "Use your Health data for predictions").tap()
                    }
                    while finishes == 0 {
                        await Task.yield()
                    }
                }

                #expect(finishes == 1)
                verify(healthService).requestFeatureAuthorization().called(.once)
                verify(healthService).requestMedicationAuthorization().called(.never)
                verify(record).markSeen(.value([.health])).called(.once)
            }
        }
    }

    // HealthKit can fail to ask; the onboarding goes on all the same, as the app works without it.
    @Test func aHealthQuestionThatFailsStillGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.migraineRiskService.register { MockMigraineRiskService() }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .requestFeatureAuthorization().willProduce { DeferredTask { throw HealthServiceError.unavailable }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.health]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Use your Health data for predictions") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your Health data for predictions").tap()
                    }
                    while finishes == 0 {
                        await Task.yield()
                    }
                }

                #expect(finishes == 1)
            }
        }
    }

    @Test func theMedicationsPageSaysWhatItReadsAndAllowShowsHealthsListThenGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.migraineRiskService.register { MockMigraineRiskService() }
                let healthService = MockHealthService()
                given(healthService)
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                    .requestMedicationAuthorization().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.medications]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                var allowHint: String?
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Use your medications for predictions") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Your medications, for predictions")
                        allowHint = try view.find(button: "Use your medications for predictions").accessibilityHint().string()
                        try view.find(button: "Use your medications for predictions").tap()
                    }
                    while finishes == 0 {
                        await Task.yield()
                    }
                }

                #expect(allowHint == "Shows the Health app's list of your medications to pick from.")
                #expect(finishes == 1)
                verify(healthService).requestMedicationAuthorization().called(.once)
                verify(record).markSeen(.value([.medications])).called(.once)
            }
        }
    }

    @Test func theCalendarPageSaysWhatItReadsAndAllowAsksForAccessThenGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                let calendarService = MockCalendarService()
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .requestAccess().willProduce { DeferredTask { CalendarAccess.allowed }.eraseToAnyUnitOfWork() }
                Container.calendarService.register { calendarService }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.calendar]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                let why = """
                    Headfront can learn whether busy days come before your pain. It reads only how busy each \
                    day is, on this iPhone, and never what's on it.
                    """
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Use your calendar") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: why)
                        try view.find(button: "Use your calendar").tap()
                    }
                    while finishes == 0 {
                        await Task.yield()
                    }
                }

                #expect(finishes == 1)
                verify(calendarService).requestAccess().called(.once)
                verify(record).markSeen(.value([.calendar])).called(.once)
            }
        }
    }

    /// A permission page added after the first onboarding.
    enum Permission: String, CaseIterable, CustomTestStringConvertible {
        case notifications
        case health
        case medications
        case calendar

        var testDescription: String { rawValue }

        var page: OnboardingPage {
            switch self {
            case .notifications: .notifications
            case .health: .health
            case .medications: .medications
            case .calendar: .calendar
            }
        }

        /// The page's button that asks.
        var allow: String {
            switch self {
            case .notifications: "Allow notifications"
            case .health: "Use your Health data for predictions"
            case .medications: "Use your medications for predictions"
            case .calendar: "Use your calendar"
            }
        }
    }

    @Test(arguments: Permission.allCases)
    func notNowGoesOnWithoutAsking(permission: Permission) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                let riskService = MockMigraineRiskService()
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.notDetermined)
                Container.calendarService.register { calendarService }
                Container.deviceSync.register { MockDeviceSync() }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([permission.page]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                var notNowHint: String?
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: permission.allow) }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        notNowHint = try view.find(button: "Not now").accessibilityHint().string()
                        try view.find(button: "Not now").tap()
                    }
                }

                #expect(notNowHint == "Goes on without asking.")
                #expect(finishes == 1)
                verify(riskService).requestNotificationPermission().called(.never)
                verify(healthService).requestFeatureAuthorization().called(.never)
                verify(healthService).requestMedicationAuthorization().called(.never)
                verify(calendarService).requestAccess().called(.never)
                verify(record).markSeen(.value([permission.page])).called(.once)
            }
        }
    }

    @Test func theSyncPageSaysItIsOnAndNotNowTurnsItOffAndTracksTheSwitch() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    Container.analyticsClient.register { MockAnalyticsClient() }
                    Container.barometerService.register { MockBarometerService() }
                    Container.locationService.register { MockLocationService() }
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    Container.calendarService.register { MockCalendarService() }
                    let deviceSync = MockDeviceSync()
                    given(deviceSync)
                        .status.willReturn(.syncing)
                        .isUntouched.willReturn(true)
                        .setEnabled(.any).willProduce { _ in DeferredTask { SyncStatus.off }.eraseToAnyUnitOfWork() }
                    Container.deviceSync.register { deviceSync }
                    Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                    Container.migraineLogStore.register { MockMigraineLogStore() }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.sync]))
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    Container.announcementService.useProduction()
                    let why = """
                        Keeps your log and pressure history the same on each device signed in to your iCloud \
                        account, sealed so only your devices can read them.
                        """
                    var notNowHint: String?
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Keep sync on") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in
                            _ = try view.find(text: "Sync with your other devices")
                            _ = try view.find(text: why)
                            notNowHint = try view.find(button: "Not now").accessibilityHint().string()
                            try view.find(button: "Not now").tap()
                        }
                        while finishes == 0 {
                            await Task.yield()
                        }
                    }

                    #expect(notNowHint == "Turns sync off.")
                    #expect(finishes == 1)
                    verify(deviceSync).setEnabled(.value(false)).called(.once)
                    verify(deviceSync).setEnabled(.value(true)).called(.never)
                    verify(record).markSeen(.value([.sync])).called(.once)
                }
            }
            let expectedEvents = [SyncSwitched(enabled: false)]

            let actualEvents = tracked.events(of: SyncSwitched.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test func keepSyncOnGoesOnAndChangesNothing() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    Container.analyticsClient.register { MockAnalyticsClient() }
                    Container.barometerService.register { MockBarometerService() }
                    Container.locationService.register { MockLocationService() }
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    Container.calendarService.register { MockCalendarService() }
                    let deviceSync = MockDeviceSync()
                    given(deviceSync).status.willReturn(nil)
                    given(deviceSync).isUntouched.willReturn(true)
                    Container.deviceSync.register { deviceSync }
                    Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                    Container.migraineLogStore.register { MockMigraineLogStore() }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.sync]))
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    Container.announcementService.useProduction()
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Keep sync on") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Keep sync on").tap()
                        }
                    }

                    #expect(finishes == 1)
                    verify(deviceSync).setEnabled(.any).called(.never)
                }
            }
            let expectedEvents: [SyncSwitched] = []

            let actualEvents = tracked.events(of: SyncSwitched.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test func theMainKindPageMarksTheKindPickedNowAndATapKeepsTheKindTappedThenGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                let kindPreference = MockMainPainKindPreference()
                given(kindPreference)
                    .kind.willReturn(.migraine)
                    .isPicked.willReturn(false)
                    .setKind(.any).willReturn()
                Container.mainPainKindPreference.register { kindPreference }
                let emptyLog = MockMigraineLogStore()
                given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { emptyLog }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.mainKind]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                var migraineSelected: Bool?
                var headacheSelected: Bool?
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: "Your main kind of pain") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(button: "Joint pain")
                        _ = try view.find(button: "Back pain")
                        _ = try view.find(button: "Not now")
                        migraineSelected = try view.find(button: "Migraine").accessibilityTraits().contains(.isSelected)
                        headacheSelected = try view.find(button: "Headache").accessibilityTraits().contains(.isSelected)
                        try view.find(button: "Headache").tap()
                    }
                }

                #expect(migraineSelected == true)
                #expect(headacheSelected == false)
                #expect(finishes == 1)
                verify(kindPreference).setKind(.value(.headache)).called(.once)
                verify(record).markSeen(.value([.mainKind])).called(.once)
            }
        }
    }

    @Test func notNowOnTheMainKindPageKeepsTheKindAndGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.analyticsClient.register { MockAnalyticsClient() }
                Container.barometerService.register { MockBarometerService() }
                Container.locationService.register { MockLocationService() }
                Container.migraineRiskService.register { MockMigraineRiskService() }
                Container.healthService.register { MockHealthService() }
                Container.calendarService.register { MockCalendarService() }
                Container.deviceSync.register { MockDeviceSync() }
                let kindPreference = MockMainPainKindPreference()
                given(kindPreference).kind.willReturn(.migraine)
                given(kindPreference).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { kindPreference }
                let emptyLog = MockMigraineLogStore()
                given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { emptyLog }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.mainKind]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: "Your main kind of pain") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Not now").tap()
                    }
                }

                #expect(finishes == 1)
                verify(kindPreference).setKind(.any).called(.never)
            }
        }
    }
}
