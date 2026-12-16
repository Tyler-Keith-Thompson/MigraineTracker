import Afluent
import ConcurrencyExtras
import DependencyInjection
import LocationService
import Mockable
import SwiftUI
import Testing
import ViewInspector
@testable import LocationPermissionFeature

// withMainSerialExecutor swaps a process-wide hook, which races when `swift test` runs several
// targets in one process. Only Bazel runs this target (Package.swift leaves it out), one process
// per target, and the main actor rules out a per-test QueueExecutor, so it stays.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct LocationPermissionViewTests {
    @Test func theScreenExplainsWhyItWantsTheLocationAndThatTheAppWorksWithout() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let mockLocationService = MockLocationService()
                Container.locationService.register { mockLocationService }
                let title = "Can the app use your location?"
                let why = """
                    It notes roughly where you are each time it reads the air pressure, so your pressure \
                    history matches the places you've been. It keeps only a rough area, never your exact spot.
                    """
                let later = """
                    Later, it will also use your location to get the weather data for your area and to show \
                    the pressure around you on a map.
                    """
                let without = """
                    You can say no. The app still reads the pressure from your iPhone, and you can turn \
                    location on later in Settings.
                    """
                var finishes = 0

                let sut = LocationPermissionView { finishes += 1 }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: title)
                        _ = try view.find(text: why)
                        _ = try view.find(text: later)
                        _ = try view.find(text: without)
                        _ = try view.find(button: "Allow location")
                        _ = try view.find(button: "Not now")
                    }
                }

                #expect(finishes == 0)
                verify(mockLocationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    @Test func allowAsksTheServiceAndFinishesOnceThePersonAnswers() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let mockLocationService = MockLocationService()
                given(mockLocationService).requestWhenInUseAuthorization().willProduce {
                    DeferredTask { LocationAuthorizationStatus.authorizedWhenInUse }
                }
                Container.locationService.register { mockLocationService }
                let (finished, finish) = AsyncStream.makeStream(of: Void.self)

                let sut = LocationPermissionView { finish.yield() }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var gate = finished.makeAsyncIterator()
                    await gate.next()
                }

                verify(mockLocationService).requestWhenInUseAuthorization().called(.once)
            }
        }
    }

    @Test func aPersonWhoSaysNoAtThePromptStillGoesOn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let mockLocationService = MockLocationService()
                given(mockLocationService).requestWhenInUseAuthorization().willProduce {
                    DeferredTask { LocationAuthorizationStatus.denied }
                }
                Container.locationService.register { mockLocationService }
                let (finished, finish) = AsyncStream.makeStream(of: Void.self)

                let sut = LocationPermissionView { finish.yield() }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var gate = finished.makeAsyncIterator()
                    await gate.next()
                }

                verify(mockLocationService).requestWhenInUseAuthorization().called(.once)
            }
        }
    }

    @Test func allowWaitsForTheAnswerWithBothButtonsDisabled() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let answer = SingleValueSubject<LocationAuthorizationStatus>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let mockLocationService = MockLocationService()
                given(mockLocationService).requestWhenInUseAuthorization().willProduce {
                    ask.yield()
                    return DeferredTask { try await answer.execute() }
                }
                Container.locationService.register { mockLocationService }
                let (finished, finish) = AsyncStream.makeStream(of: Void.self)
                var finishes = 0
                var finishesWhileAsking: Int?
                var allowDisabled: Bool?
                var notNowDisabled: Bool?
                let expectedFinishesWhileAsking = 0
                let expectedFinishes = 1

                let sut = LocationPermissionView {
                    finishes += 1
                    finish.yield()
                }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                    try await sut.inspection.inspect { view in
                        allowDisabled = try view.find(button: "Allow location").isDisabled()
                        notNowDisabled = try view.find(button: "Not now").isDisabled()
                    }
                    finishesWhileAsking = finishes
                    try answer.send(.authorizedWhenInUse)
                    var finishedGate = finished.makeAsyncIterator()
                    await finishedGate.next()
                }

                #expect(allowDisabled == true)
                #expect(notNowDisabled == true)
                #expect(finishesWhileAsking == expectedFinishesWhileAsking)
                #expect(finishes == expectedFinishes)
            }
        }
    }

    @Test func notNowFinishesAtOnceWithoutAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let mockLocationService = MockLocationService()
                given(mockLocationService).requestWhenInUseAuthorization().willProduce {
                    DeferredTask { LocationAuthorizationStatus.authorizedWhenInUse }
                }
                Container.locationService.register { mockLocationService }
                let expected = 1
                var finishes = 0

                let sut = LocationPermissionView { finishes += 1 }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Not now").tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(button: "Allow location")
                    }
                }

                #expect(finishes == expected)
                verify(mockLocationService).requestWhenInUseAuthorization().called(.never)
            }
        }
    }

    @Test func leavingTheScreenWhileTheSystemAsksDoesNotFinish() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let answer = SingleValueSubject<LocationAuthorizationStatus>()
                let cancelled = SingleValueSubject<Void>()
                let (asked, ask) = AsyncStream.makeStream(of: Void.self)
                let mockLocationService = MockLocationService()
                given(mockLocationService).requestWhenInUseAuthorization().willProduce {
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
                Container.locationService.register { mockLocationService }
                let expected = 0
                var finishes = 0

                let sut = LocationPermissionView { finishes += 1 }
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Allow location").tap()
                    }
                    var askedGate = asked.makeAsyncIterator()
                    await askedGate.next()
                }
                try await cancelled.execute()
                // Nothing follows a skipped onFinish for the test to wait on, so it lets the screen's
                // cancelled task run to its end, on the one serial executor, before counting.
                await Task.megaYield()

                #expect(finishes == expected)
            }
        }
    }
}
