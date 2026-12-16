import Afluent
import BarometerService
import ConcurrencyExtras
import DependencyInjection
import Foundation
import LocationService
import Mockable
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
@testable import HomeFeature
@testable import PressureUnits

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// Each test steers the readings through the continuation the mocked barometer hands it: the mock's
// sequence sends its continuation through `started` when the screen starts reading, and the test
// yields readings and finishes the sequence through it. A save the mocked store makes sends its
// readings through a gate, so the test knows the screen has shown the reading before it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewTests {
    @Test func theScreenSaysItIsReadingBeforeTheFirstReadingArrives() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                let expected = "Reading the air pressure"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                }

                verify(historyStore).append(.any).called(.never)
            }
        }
    }

    @Test func theScreenShowsAReadingInInchesOfMercuryWithItsTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                let expectedPressure = "29.92"
                let expectedUnit = "inHg"
                // The en_US short time puts a narrow no-break space before the AM/PM marker.
                let expectedTime = "Updated 3:42\u{202F}PM"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    _ = try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                        _ = try view.find(text: expectedTime)
                    }
                }
            }
        }
    }

    @Test func theReadingIsOneAccessibilityElementSayingThePressureAndTheTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                let expected = "Air pressure 29.92 inches of mercury, updated 3:42\u{202F}PM"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                var actual: String?
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    _ = try await saved.execute()

                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func eachReadingIsSavedToTheHistoryOnce() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_620),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaved = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                let expected = "29.80"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    continuation.yield(second)
                    try await secondSaved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                }

                verify(historyStore)
                    .append(.value([first])).called(.once)
                    .append(.value([second])).called(.once)
                    .append(.any).called(2)
            }
        }
    }

    @Test func aFailedSaveLeavesTheReadingOnTheScreenAndTheNextReadingStillShows() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_620),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstFailed = SingleValueSubject<Void>()
                let secondFailed = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore)
                    .append(.value([first])).willProduce { _ in
                        DeferredTask {
                            try? firstFailed.send()
                            throw PressureHistoryError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                    .append(.value([second])).willProduce { _ in
                        DeferredTask {
                            try? secondFailed.send()
                            throw PressureHistoryError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                let expectedFirst = "29.92"
                let expectedSecond = "29.80"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstFailed.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedFirst)
                    }
                    continuation.yield(second)
                    try await secondFailed.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedSecond)
                    }
                }
            }
        }
    }

    @Test func aSlowSaveDoesNotHoldTheNextReadingBack() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_620),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaving = SingleValueSubject<Void>()
                let releaseFirst = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore)
                    .append(.value([first])).willProduce { _ in
                        DeferredTask {
                            try? firstSaving.send()
                            try await releaseFirst.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                let expected = "29.80"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaving.execute()
                    continuation.yield(second)
                    try await secondSaved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                    try? releaseFirst.send()
                }
            }
        }
    }

    @Test func leavingTheScreenCancelsTheSaveStillRunning() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saving = SingleValueSubject<Void>()
                let neverReleased = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in
                    DeferredTask {
                        try? saving.send()
                        do {
                            try await neverReleased.execute()
                        } catch {
                            try? cancelled.send()
                            throw error
                        }
                    }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saving.execute()
                }
                try await cancelled.execute()

                verify(historyStore).append(.any).called(.once)
            }
        }
    }

    @Test func theScreenSaysSoWhenTheDeviceHasNoBarometer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                let expected = "No barometer"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .unavailable)

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressure")
                    }
                }

                verify(historyStore).append(.any).called(.never)
            }
        }
    }

    @Test func theScreenOffersSettingsWhenMotionAccessIsOff() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let opened = SingleValueSubject<URL>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                let expected = try #require(URL(string: UIApplication.openSettingsURLString))

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(
                    sut.environment(\.openURL, OpenURLAction { url in
                        try? opened.send(url)
                        return .handled
                    })
                ) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .notAuthorized)

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Motion access is off")
                        try view.find(button: "Open Settings").tap()
                    }
                }
                let actual = try await opened.execute()

                #expect(actual == expected)
            }
        }
    }

    @Test func theSettingsButtonSaysWhatItIsFor() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                let expected = "Open Settings to turn on Motion & Fitness"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                var actual: String?
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .notAuthorized)

                    try await sut.inspection.inspect { view in
                        actual = try view.find(button: "Open Settings").accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func theLastReadingStaysWhenTheReadingsEndWithoutAnError() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                let expected = "29.92"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    continuation.finish()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                }
            }
        }
    }

    @Test func aReadingSavedOnceThePersonHasAllowedTheLocationCarriesIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask { LocationService::Coordinate(latitude: 51.51, longitude: -0.13) }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                let expected = [
                    PressureReading(
                        pressure: Measurement(value: 101.325, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                        source: .barometer,
                        location: BarometerService::Coordinate(latitude: 51.51, longitude: -0.13)
                    )
                ]

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                var actual: [PressureReading]?
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    actual = try await saved.execute()
                }

                #expect(actual == expected)
            }
        }
    }

    @Test(arguments: [LocationError.notAuthorized, .unavailable])
    func aReadingSavedWithoutALocationIsKeptWithNone(error: LocationError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                // notAuthorized is a person who refused, or was never asked; unavailable, a device
                // that couldn't tell where it is.
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw error }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                let expected = [reading]

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                var actual: [PressureReading]?
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    actual = try await saved.execute()
                }

                #expect(actual == expected)
                #expect(actual?.first?.location == nil)
            }
        }
    }

    @Test func theReadingShowsBeforeItsLocationArrives() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let locating = SingleValueSubject<Void>()
                let releaseLocation = SingleValueSubject<Void>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask {
                        try? locating.send()
                        try await releaseLocation.execute()
                        return LocationService::Coordinate(latitude: 40.71, longitude: -74.01)
                    }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                let expectedPressure = "29.92"
                let expectedLocation = BarometerService::Coordinate(latitude: 40.71, longitude: -74.01)

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let sut = HomeView()
                var actual: [PressureReading]?
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await locating.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                    }
                    verify(historyStore).append(.any).called(.never)
                    try releaseLocation.send()
                    actual = try await saved.execute()
                }

                #expect(actual?.first?.location == expectedLocation)
            }
        }
    }

    // The real preference, over a defaults suite of the test's own, unique to the run since defaults
    // are shared between processes, and removed when the test ends, so what the screen shows comes
    // from the preference's own default.
    @Test func aPersonWhoHasNotPickedAUnitSeesInchesOfMercury() async throws {
        let suiteName = "HomeViewTests.notPicked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.pressureUnitDefaults.register { defaults }
                Container.pressureUnitPreference.useProduction()
                let expectedPressure = "29.92"
                let expectedUnit = "inHg"
                let expectedSwitch = "Show in hPa"

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                        _ = try view.find(button: expectedSwitch)
                    }
                }
            }
        }
    }

    @Test func aPersonWhoPickedHectopascalsSeesWholeHectopascals() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.pressureUnitPreference.register { unitPreference }
                let expectedPressure = "1013"
                let expectedUnit = "hPa"
                let expectedLabel = "Air pressure 1013 hectopascals, updated 3:42\u{202F}PM"
                let expectedSwitch = "Show in inHg"

                let sut = HomeView()
                var actualLabel: String?
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                        _ = try view.find(button: expectedSwitch)
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                verify(unitPreference).setUnit(.any).called(.never)
            }
        }
    }

    // The real preference again: after the switch, a preference made afresh over defaults opened
    // afresh on the same suite, as the next launch makes them, reads the person's pick.
    @Test func switchingToHectopascalsShowsThemAndKeepsThePickForTheNextLaunch() async throws {
        let suiteName = "HomeViewTests.switchToHectopascals.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.pressureUnitDefaults.register { defaults }
                Container.pressureUnitPreference.useProduction()
                let expectedPressure = "1013"
                let expectedUnit = "hPa"
                let expectedSwitch = "Show in inHg"
                let expectedPick = PressureUnit.hectopascals

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Show in hPa").tap()
                    }

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                        _ = try view.find(button: expectedSwitch)
                    }
                }
                Container.pressureUnitDefaults.register { reopened }
                let actualPick = Container.pressureUnitPreference().unit

                #expect(actualPick == expectedPick)
            }
        }
    }

    @Test func switchingTwiceGoesBackToInchesOfMercuryAndKeepsEachPick() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                given(unitPreference).setUnit(.any).willReturn()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.pressureUnitPreference.register { unitPreference }
                let expectedPressure = "29.92"
                let expectedUnit = "inHg"

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Show in hPa").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Show in inHg").tap()
                    }

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                    }
                }

                verify(unitPreference)
                    .setUnit(.value(.hectopascals)).called(.once)
                    .setUnit(.value(.inchesOfMercury)).called(.once)
                    .setUnit(.any).called(2)
            }
        }
    }

    @Test(arguments: [
        (PressureUnit.inchesOfMercury, "Show in hPa", "Show pressure in hectopascals"),
        (.hectopascals, "Show in inHg", "Show pressure in inches of mercury")
    ])
    func theUnitSwitchSaysWhichUnitItShows(unit: PressureUnit, title: String, expected: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(unit)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.pressureUnitPreference.register { unitPreference }

                let sut = HomeView()
                var actual: String?
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        actual = try view.find(button: title).accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func theUnitSwitchShowsOnlyWithAReading() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.pressureUnitPreference.register { unitPreference }

                let sut = HomeView()
                var actual: Bool?
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()

                    try await sut.inspection.inspect { view in
                        actual = (try? view.find(button: "Show in hPa")) != nil
                    }
                }

                #expect(actual == false)
            }
        }
    }
}
