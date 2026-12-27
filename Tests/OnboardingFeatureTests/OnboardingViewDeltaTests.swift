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
// The onboarding shown at launch, `.unseenPages`: it first finds which unseen pages the person
// decided elsewhere, so each test looks until the page it expects is there. Every service answers
// undecided unless the test says otherwise.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingViewDeltaTests {
    @Test func aPersonWhoHasSeenNoPageSeesTheWholeOnboardingAndSkipKeepsEveryPageSeen() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                    let riskService = MockMigraineRiskService()
                    given(riskService).notificationPermission().willProduce {
                        DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork()
                    }
                    Container.migraineRiskService.register { riskService }
                    let healthService = MockHealthService()
                    given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                    Container.healthService.register { healthService }
                    let calendarService = MockCalendarService()
                    given(calendarService).access.willReturn(.notDetermined)
                    Container.calendarService.register { calendarService }
                    let deviceSync = MockDeviceSync()
                    given(deviceSync).status.willReturn(.syncing)
                    given(deviceSync).isUntouched.willReturn(true)
                    Container.deviceSync.register { deviceSync }
                    let kindPreference = MockMainPainKindPreference()
                    given(kindPreference).kind.willReturn(.migraine)
                    given(kindPreference).isPicked.willReturn(false)
                    Container.mainPainKindPreference.register { kindPreference }
                    let emptyLog = MockMigraineLogStore()
                    given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    Container.migraineLogStore.register { emptyLog }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn([])
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    Container.announcementService.useProduction()
                    let expectedSeen = Set(OnboardingPage.allCases)
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(text: "Weather is a common migraine trigger") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Skip").tap()
                        }
                    }

                    #expect(finishes == 1)
                    verify(record).markSeen(.value(expectedSeen)).called(.once)
                }
            }
            let expectedEvents = [OnboardingEnded(outcome: .skipped, pageCount: 12)]

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    // The migration, through the real record: the first onboarding's finished mark reads as its
    // pages seen, so only the pages added since show.
    @Test func aPersonWhoFinishedTheFirstOnboardingSeesOnlyTheNewPagesAndSkipKeepsThemSeen() async throws {
        let suiteName = "OnboardingViewDeltaTests.migrated.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "onboardingFinished")
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                    let riskService = MockMigraineRiskService()
                    given(riskService).notificationPermission().willProduce {
                        DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork()
                    }
                    Container.migraineRiskService.register { riskService }
                    let healthService = MockHealthService()
                    given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                    Container.healthService.register { healthService }
                    let calendarService = MockCalendarService()
                    given(calendarService).access.willReturn(.notDetermined)
                    Container.calendarService.register { calendarService }
                    let deviceSync = MockDeviceSync()
                    given(deviceSync).status.willReturn(.syncing)
                    given(deviceSync).isUntouched.willReturn(true)
                    Container.deviceSync.register { deviceSync }
                    let kindPreference = MockMainPainKindPreference()
                    given(kindPreference).kind.willReturn(.migraine)
                    given(kindPreference).isPicked.willReturn(false)
                    Container.mainPainKindPreference.register { kindPreference }
                    let emptyLog = MockMigraineLogStore()
                    given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    Container.migraineLogStore.register { emptyLog }
                    Container.onboardingDefaults.register { defaults }
                    Container.onboardingRecord.useProduction()
                    Container.announcementService.useProduction()
                    let record = Container.onboardingRecord()
                    let expectedSeen = Set(OnboardingPage.allCases)
                    var weatherShown: Bool?
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(text: "Notifications when your risk is high") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in
                            weatherShown = (try? view.find(text: "Weather is a common migraine trigger")) != nil
                            try view.find(button: "Skip").tap()
                        }
                    }
                    let actualSeen = record.seenPages

                    #expect(weatherShown == false)
                    #expect(finishes == 1)
                    #expect(actualSeen == expectedSeen)
                }
            }
            let expectedEvents = [OnboardingEnded(outcome: .skipped, pageCount: 6)]

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test func somePagesSeenShowOnlyTheRestInOrderThenFinish() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(false)
                    Container.analyticsClient.register { analytics }
                    let barometerService = MockBarometerService()
                    given(barometerService).isAvailable.willReturn(true)
                    Container.barometerService.register { barometerService }
                    Container.locationService.register { MockLocationService() }
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    let calendarService = MockCalendarService()
                    given(calendarService).access.willReturn(.notDetermined)
                    Container.calendarService.register { calendarService }
                    Container.deviceSync.register { MockDeviceSync() }
                    let kindPreference = MockMainPainKindPreference()
                    given(kindPreference).kind.willReturn(.migraine)
                    given(kindPreference).isPicked.willReturn(false)
                    Container.mainPainKindPreference.register { kindPreference }
                    let emptyLog = MockMigraineLogStore()
                    given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    Container.migraineLogStore.register { emptyLog }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([.calendar, .mainKind]))
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    Container.announcementService.useProduction()
                    let expectedSeen: Set<OnboardingPage> = [.calendar, .mainKind]
                    var notificationsShown: Bool?
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Use your calendar") }) == nil {
                            await Task.yield()
                        }
                        try await sut.inspection.inspect { view in
                            notificationsShown = (try? view.find(text: "Notifications when your risk is high")) != nil
                            try view.find(button: "Not now").tap()
                        }
                        try await sut.inspection.inspect { view in
                            _ = try view.find(text: "Your main kind of pain")
                            try view.find(button: "Not now").tap()
                        }
                    }

                    #expect(notificationsShown == false)
                    #expect(finishes == 1)
                    verify(record).markSeen(.value(expectedSeen)).called(.once)
                    verify(calendarService).requestAccess().called(.never)
                    verify(kindPreference).setKind(.any).called(.never)
                }
            }
            let expectedEvents = [OnboardingEnded(outcome: .finished, pageCount: 2)]

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    @Test func everyPageSeenFinishesAtOnceWithoutTracking() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    Container.analyticsClient.register { MockAnalyticsClient() }
                    let barometerService = MockBarometerService()
                    given(barometerService).isAvailable.willReturn(true)
                    Container.barometerService.register { barometerService }
                    Container.locationService.register { MockLocationService() }
                    Container.migraineRiskService.register { MockMigraineRiskService() }
                    Container.healthService.register { MockHealthService() }
                    Container.calendarService.register { MockCalendarService() }
                    Container.deviceSync.register { MockDeviceSync() }
                    Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                    Container.migraineLogStore.register { MockMigraineLogStore() }
                    let record = MockOnboardingRecord()
                    given(record).seenPages.willReturn(Set(OnboardingPage.allCases))
                    given(record).markSeen(.any).willReturn()
                    Container.onboardingRecord.register { record }
                    Container.announcementService.useProduction()
                    let expectedSeen: Set<OnboardingPage> = []
                    var finishes = 0

                    let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        while finishes == 0 {
                            await Task.yield()
                        }
                    }

                    #expect(finishes == 1)
                    verify(record).markSeen(.value(expectedSeen)).called(.once)
                }
            }
            let expectedEvents: [OnboardingEnded] = []

            let actualEvents = tracked.events(of: OnboardingEnded.self)
            #expect(actualEvents == expectedEvents)
        }
    }

    /// A page whose decision the person made elsewhere, and how.
    enum Decided: String, CaseIterable, CustomTestStringConvertible {
        case motionAllowed
        case motionRefused
        case motionWithoutBarometer
        case locationAllowed
        case locationRefused
        case sharingOn
        case notificationsAllowed
        case notificationsRefused
        case healthAsked
        case healthUnavailable
        case medicationsShared
        case calendarAllowed
        case calendarRefused
        case syncOff
        case syncAccountTaken
        case mainKindPicked
        case mainKindMigrainePicked
        case mainKindEntryLogged

        var testDescription: String { rawValue }

        /// The page decided.
        var page: OnboardingPage {
            switch self {
            case .motionAllowed, .motionRefused, .motionWithoutBarometer: .motion
            case .locationAllowed, .locationRefused: .location
            case .sharingOn: .sharing
            case .notificationsAllowed, .notificationsRefused: .notifications
            case .healthAsked, .healthUnavailable: .health
            case .medicationsShared: .medications
            case .calendarAllowed, .calendarRefused: .calendar
            case .syncOff, .syncAccountTaken: .sync
            case .mainKindPicked, .mainKindMigrainePicked, .mainKindEntryLogged: .mainKind
            }
        }
    }

    // Each page the only one unseen: one decided elsewhere (granted, refused, or set in Settings) or
    // for a feature already in use (an iCloud account taken, a main kind picked, migraine included,
    // or an entry logged) is passed over, kept seen, and nothing is asked.
    @Test(arguments: Decided.allCases)
    func aPageAlreadyDecidedElsewhereIsNotShownAndIsKeptSeen(decided: Decided) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(decided == .sharingOn)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(decided != .motionWithoutBarometer)
                given(barometerService).authorizationStatus.willReturn(
                    decided == .motionAllowed ? .authorized : decided == .motionRefused ? .denied : .notDetermined
                )
                Container.barometerService.register { barometerService }
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(
                    decided == .locationAllowed ? .authorizedWhenInUse : decided == .locationRefused ? .denied : .notDetermined
                )
                Container.locationService.register { locationService }
                let notificationPermission: NotificationPermission = decided == .notificationsAllowed
                    ? .allowed
                    : decided == .notificationsRefused ? .denied : .undecided
                let riskService = MockMigraineRiskService()
                given(riskService).notificationPermission().willProduce { DeferredTask { notificationPermission }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let featureAccess: HealthFeatureAccess = decided == .healthAsked
                    ? .requested
                    : decided == .healthUnavailable ? .unavailable : .notRequested
                let medicationAccess: MedicationAccess = decided == .medicationsShared ? .shared(count: 2) : .noneShared
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { featureAccess }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { medicationAccess }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(
                    decided == .calendarAllowed ? .allowed : decided == .calendarRefused ? .refused : .notDetermined
                )
                Container.calendarService.register { calendarService }
                let deviceSync = MockDeviceSync()
                // A pass not yet ended this launch, so only the state kept says the account was taken.
                given(deviceSync).status.willReturn(decided == .syncOff ? .off : nil)
                given(deviceSync).isUntouched.willReturn(decided != .syncAccountTaken)
                Container.deviceSync.register { deviceSync }
                let kindPreference = MockMainPainKindPreference()
                given(kindPreference).kind.willReturn(decided == .mainKindPicked ? .headache : .migraine)
                given(kindPreference).isPicked.willReturn(decided == .mainKindPicked || decided == .mainKindMigrainePicked)
                Container.mainPainKindPreference.register { kindPreference }
                let entries = decided == .mainKindEntryLogged ? [MigraineEntry(start: Date(timeIntervalSince1970: 1_800_000_000))] : []
                let log = MockMigraineLogStore()
                given(log).entries(in: .any).willProduce { _ in DeferredTask { entries }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { log }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([decided.page]))
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                let expectedSeen: Set<OnboardingPage> = [decided.page]
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while finishes == 0 {
                        await Task.yield()
                    }
                }

                #expect(finishes == 1, "\(decided)")
                verify(record).markSeen(.value(expectedSeen)).called(.once)
                verify(barometerService).requestAuthorization().called(.never)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
                verify(riskService).requestNotificationPermission().called(.never)
                verify(healthService).requestFeatureAuthorization().called(.never)
                verify(healthService).requestMedicationAuthorization().called(.never)
                verify(calendarService).requestAccess().called(.never)
            }
        }
    }

    /// A page the person hasn't decided, and how it reads.
    enum Undecided: String, CaseIterable, CustomTestStringConvertible {
        case motion
        case location
        case notifications
        case health
        case medicationsNoneShared
        case calendar
        case sync
        case mainKind

        var testDescription: String { rawValue }

        var page: OnboardingPage {
            switch self {
            case .motion: .motion
            case .location: .location
            case .notifications: .notifications
            case .health: .health
            case .medicationsNoneShared: .medications
            case .calendar: .calendar
            case .sync: .sync
            case .mainKind: .mainKind
            }
        }

        /// What only the page shows once its answer has been read.
        var shown: String {
            switch self {
            case .motion: "Allow motion access"
            case .location: "Allow location"
            case .notifications: "Allow notifications"
            case .health: "Use your Health data for predictions"
            case .medicationsNoneShared: "Use your medications for predictions"
            case .calendar: "Use your calendar"
            case .sync: "Keep sync on"
            case .mainKind: "Your main kind of pain"
            }
        }
    }

    // The other side of the rule: a page not yet decided (medications with none shared included,
    // as HealthKit's sheet is how the person picks some) shows.
    @Test(arguments: Undecided.allCases)
    func aPageNotYetDecidedIsShown(undecided: Undecided) async throws {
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
                let riskService = MockMigraineRiskService()
                given(riskService).notificationPermission().willProduce {
                    DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.notDetermined)
                Container.calendarService.register { calendarService }
                let deviceSync = MockDeviceSync()
                given(deviceSync).status.willReturn(.syncing)
                given(deviceSync).isUntouched.willReturn(true)
                Container.deviceSync.register { deviceSync }
                let kindPreference = MockMainPainKindPreference()
                given(kindPreference).kind.willReturn(.migraine)
                given(kindPreference).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { kindPreference }
                let emptyLog = MockMigraineLogStore()
                given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { emptyLog }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(Set(OnboardingPage.allCases).subtracting([undecided.page]))
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: undecided.shown) }) == nil {
                        await Task.yield()
                    }
                }

                #expect(finishes == 0, "\(undecided)")
                verify(record).markSeen(.any).called(.never)
            }
        }
    }

    // Decided pages among unseen ones are passed over, and the first undecided after them shows.
    @Test func decidedPagesAmongUnseenOnesArePassedOverToTheNextUndecidedOne() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                Container.locationService.register { MockLocationService() }
                let riskService = MockMigraineRiskService()
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.allowed }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                Container.calendarService.register { calendarService }
                let deviceSync = MockDeviceSync()
                given(deviceSync).status.willReturn(.off)
                given(deviceSync).isUntouched.willReturn(true)
                Container.deviceSync.register { deviceSync }
                let kindPreference = MockMainPainKindPreference()
                given(kindPreference).kind.willReturn(.migraine)
                given(kindPreference).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { kindPreference }
                let emptyLog = MockMigraineLogStore()
                given(emptyLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { emptyLog }
                let record = MockOnboardingRecord()
                given(record).seenPages.willReturn(OnboardingPage.firstOnboarding)
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                Container.announcementService.useProduction()
                let expectedSeen: Set<OnboardingPage> = [.notifications, .health, .medications, .calendar, .sync, .mainKind]
                var finishes = 0

                let sut = OnboardingView(showing: .unseenPages) { finishes += 1 }
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(button: "Use your medications for predictions") }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Not now").tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Your main kind of pain")
                        try view.find(button: "Skip").tap()
                    }
                }

                #expect(finishes == 1)
                verify(record).markSeen(.value(expectedSeen)).called(.once)
            }
        }
    }
}
