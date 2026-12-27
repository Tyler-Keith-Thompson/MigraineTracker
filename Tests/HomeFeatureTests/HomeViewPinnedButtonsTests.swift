import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import PainKindFeature
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// The buttons pinned to the bottom of the screen at the accessibility text sizes: the main one, and
// under it the button for another kind, whose place Undo takes while it shows. OtherKindButton keeps
// to one line only while it is pinned, which tells it from the one at the end of what scrolls. See
// HomeViewUndoTests.swift for how each test waits.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewPinnedButtonsTests {
    @Test(arguments: [DynamicTypeSize.accessibility1, .accessibility5])
    func atTheAccessibilitySizesOneTapLogsTheMainKindAndPinsOneUndoInThePlaceOfTheOtherKind(textSize: DynamicTypeSize) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewPinnedButtonsTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedKinds: [PainKind] = [.migraine]
                var actualOtherKindPinnedAtFirst: [Bool]?
                var actualOtherKindPinnedAfter: [Bool]?
                var actualUndoButtons: Int?
                var actualUndoButtonsInTheCard: Int?
                var actualCheckMarks: Int?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, textSize)
                        .environment(\.verticalSizeClass, .regular)
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        actualOtherKindPinnedAtFirst = try view.findAll(OtherKindButton.self).map { try $0.actualView().isOnOneLine }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualOtherKindPinnedAfter = try view.findAll(OtherKindButton.self).map { try $0.actualView().isOnOneLine }
                        actualUndoButtons = view.findAll(UndoButton.self).count
                        actualUndoButtonsInTheCard = try view.find(LogAnswerCard.self).findAll(UndoButton.self).count
                        actualCheckMarks = view.findAll(LoggedCheckMark.self).count
                    }
                }
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualEntries.map(\.kind) == expectedKinds)
                // Only the pinned one keeps to one line; the one at the end of what scrolls wraps.
                #expect(actualOtherKindPinnedAtFirst == [true])
                #expect(actualOtherKindPinnedAfter == [false])
                #expect(actualUndoButtons == 1)
                #expect(actualUndoButtonsInTheCard == 0)
                #expect(actualCheckMarks == 0)
            }
        }
    }

    @Test func atAnAccessibilitySizeThePinnedButtonForAnotherKindSaysSoToVoiceOverAndOpensThePanel() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewPinnedButtonsTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedLabel = "Log another kind of pain"
                var actualLabel: String?
                var actualPanelsAtFirst: Int?
                var actualPanelsAfter: Int?

                let sut = HomeView()
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, .accessibility5)
                        .environment(\.verticalSizeClass, .regular)
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        actualPanelsAtFirst = view.findAll(PainKindPicker.self).count
                        let button = try view.find(button: "Other pain")
                        actualLabel = try button.accessibilityLabel().string()
                        try button.tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualPanelsAfter = view.findAll(PainKindPicker.self).count
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(actualPanelsAtFirst == 0)
                #expect(actualPanelsAfter == 1)
            }
        }
    }

    @Test func undoPinnedAtAnAccessibilitySizeTakesTheEntryBackAndTheOtherKindIsPinnedAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewPinnedButtonsTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let words = "Migraine logged at 3:42\u{202F}PM"
                let removedWords = "Migraine removed"
                let expectedEntries: [MigraineEntry] = []
                var actualUndoButtons: Int?
                var actualOtherKindPinned: [Bool]?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, .accessibility5)
                        .environment(\.verticalSizeClass, .regular)
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Undo").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: removedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoButtons = view.findAll(UndoButton.self).count
                        actualOtherKindPinned = try view.findAll(OtherKindButton.self).map { try $0.actualView().isOnOneLine }
                    }
                }
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualEntries == expectedEntries)
                #expect(actualUndoButtons == 0)
                #expect(actualOtherKindPinned == [true])
            }
        }
    }

    @Test func onceUndosTimeIsUpAtAnAccessibilitySizeTheOtherKindIsPinnedAgainAndNoCheckMarkAppears() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewPinnedButtonsTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let words = "Migraine logged at 3:42\u{202F}PM"
                var actualUndoButtonsAtFirst: Int?
                var actualUndoButtonsAfter: Int?
                var actualOtherKindPinned: [Bool]?
                var actualWordsAfter: Bool?
                var actualCheckMarks: Int?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, .accessibility5)
                        .environment(\.verticalSizeClass, .regular)
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoButtonsAtFirst = view.findAll(UndoButton.self).count
                    }
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: .seconds(10))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoButtonsAfter = view.findAll(UndoButton.self).count
                        actualOtherKindPinned = try view.findAll(OtherKindButton.self).map { try $0.actualView().isOnOneLine }
                        actualWordsAfter = (try? view.find(text: words)) != nil
                        actualCheckMarks = view.findAll(LoggedCheckMark.self).count
                    }
                }

                #expect(actualUndoButtonsAtFirst == 1)
                #expect(actualUndoButtonsAfter == 0)
                #expect(actualOtherKindPinned == [true])
                #expect(actualWordsAfter == true)
                #expect(actualCheckMarks == 0)
            }
        }
    }

    @Test func atAnAccessibilitySizeInACompactHeightUndoAndTheCheckMarkStayInTheCard() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewPinnedButtonsTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let words = "Migraine logged at 3:42\u{202F}PM"
                var actualUndoButtons: Int?
                var actualUndoButtonsInTheCard: Int?
                var actualCheckMarks: Int?
                var actualOtherKindPinned: [Bool]?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, .accessibility5)
                        .environment(\.verticalSizeClass, .compact)
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoButtons = view.findAll(UndoButton.self).count
                        actualUndoButtonsInTheCard = try view.find(LogAnswerCard.self).findAll(UndoButton.self).count
                        actualCheckMarks = view.findAll(LoggedCheckMark.self).count
                        actualOtherKindPinned = try view.findAll(OtherKindButton.self).map { try $0.actualView().isOnOneLine }
                    }
                }

                #expect(actualUndoButtons == 1)
                #expect(actualUndoButtonsInTheCard == 1)
                #expect(actualCheckMarks == 1)
                #expect(actualOtherKindPinned == [false])
            }
        }
    }

    // 335 points is what a 375-point iPhone leaves between the margins, the narrowest without zoom.
    @Test(arguments: [DynamicTypeSize.accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5])
    func thePinnedButtonForAnotherKindIsAtLeast44PointsTallAndOneLine(textSize: DynamicTypeSize) {
        let proposal = CGSize(width: 335, height: CGFloat.greatestFiniteMagnitude)
        let oneLine = UIHostingController(
            rootView: Button("Other pain") {}.buttonStyle(.text).environment(\.dynamicTypeSize, textSize)
        )
        let sut = UIHostingController(
            rootView: OtherKindButton(isOnOneLine: true, isBusy: false) {}.environment(\.dynamicTypeSize, textSize)
        )

        let expectedHeight = oneLine.sizeThatFits(in: proposal).height
        let actualHeight = sut.sizeThatFits(in: proposal).height

        #expect(actualHeight >= 44)
        #expect(actualHeight == expectedHeight)
    }
}
