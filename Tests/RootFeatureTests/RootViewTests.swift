import Afluent
import BarometerService
import ConcurrencyExtras
import DependencyInjection
import Foundation
import LocationService
import MigraineLog
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
@testable import RootFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The home screen starts reading the barometer as soon as it shows, so the mocked barometer's
// `started` gate opens once the view has moved to it. The permission screen asks nothing as it
// shows, so a test waiting for it looks until it is there: the view reads the authorization off
// the main actor first.
//
// "Not now" is the one way on these tests take: its action calls the closure this view hands the
// permission screen, which is the same whichever button the person taps. "Allow location" changes
// the permission screen's own state, which ViewInspector can't reach from here (a nested view's
// @State isn't hosted when found through its parent), and LocationPermissionViewTests pin that it
// finishes too.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewTests {
    @Test func aPersonNotYetAskedSeesTheExplanationThenTheHomeScreenAfterNotNow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.notDetermined)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { locationService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                Container.migraineLogClock.register { MockWallClock() }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let explanation = "Can the app use your location?"
                let home = "Reading the air pressure"
                var explanationBeforeNotNow: Bool?
                var homeBeforeNotNow: Bool?
                var explanationAfterNotNow: Bool?

                let sut = RootView()
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in _ = try view.find(text: explanation) }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        explanationBeforeNotNow = (try? view.find(text: explanation)) != nil
                        homeBeforeNotNow = (try? view.find(text: home)) != nil
                        try view.find(button: "Not now").tap()
                    }
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: home)
                        explanationAfterNotNow = (try? view.find(text: explanation)) != nil
                    }
                }

                #expect(explanationBeforeNotNow == true)
                #expect(homeBeforeNotNow == false)
                #expect(explanationAfterNotNow == false)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    @Test(arguments: [LocationAuthorizationStatus.restricted, .denied, .authorizedWhenInUse])
    func aPersonWhoHasAnsweredGoesStraightToTheHomeScreen(status: LocationAuthorizationStatus) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(status)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { locationService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                Container.migraineLogClock.register { MockWallClock() }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let explanation = "Can the app use your location?"
                let home = "Reading the air pressure"
                var explanationShown: Bool?

                let sut = RootView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: home)
                        explanationShown = (try? view.find(text: explanation)) != nil
                    }
                }

                #expect(explanationShown == false)
                verify(locationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    // Each screen is told apart by what only it shows, and the bar's button for it is the one
    // VoiceOver calls selected.
    @Test func theBarGoesFromHomeToHistoryToSettingsAndBackHome() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let locationService = MockLocationService()
                given(locationService).authorizationStatus.willReturn(.authorizedWhenInUse)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { locationService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                Container.migraineLogClock.register { MockWallClock() }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let home = "Reading the air pressure"
                let history = "Your pressure history and your migraines will show here, so you can see how the pressure changed before each one."
                let settings = "Pressure unit"
                let expectedSelections = ["Home", "History", "Settings", "Home"]
                var actualScreens = [String]()
                var actualSelections = [String]()

                func visible<V>(in view: InspectableView<V>) -> String {
                    [home, history, settings].filter { (try? view.find(text: $0)) != nil }.joined(separator: ", ")
                }
                func selected<V>(in view: InspectableView<V>) -> String {
                    ["Home", "History", "Settings"].filter { title in
                        (try? view.find(button: title).accessibilityTraits().contains(.isSelected)) == true
                    }.joined(separator: ", ")
                }

                let sut = RootView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        actualScreens.append(visible(in: view))
                        actualSelections.append(selected(in: view))
                        try view.find(button: "History").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualScreens.append(visible(in: view))
                        actualSelections.append(selected(in: view))
                        try view.find(button: "Settings").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualScreens.append(visible(in: view))
                        actualSelections.append(selected(in: view))
                        try view.find(button: "Home").tap()
                    }

                    try await sut.inspection.inspect { view in
                        actualScreens.append(visible(in: view))
                        actualSelections.append(selected(in: view))
                    }
                }

                #expect(actualScreens == [home, history, settings, home])
                #expect(actualSelections == expectedSelections)
            }
        }
    }
}
