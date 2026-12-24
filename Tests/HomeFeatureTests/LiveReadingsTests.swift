import Afluent
import BarometerService
import Foundation
import HistoryBackfill
import LocationService
import MigraineLog
import Mockable
import PressureHistory
import Testing
@testable import HomeFeature

// The home screen's models are main actor, and SwiftUI reads them on the main thread: a change made
// off it can be missed for good, which once left the offer to start a new history unshown. So the
// screen is told on the actor it ran the readings from. Each closure notes whether it ran on the main
// thread; they are synchronous, so `Thread.isMainThread` is available in them.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LiveReadingsTests {
    @Test func theScreenIsToldOfEachUpdateEachChangeToKeepAndAHistoryItCantOpenOnTheActorItRunsFrom() async throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let historyStore = MockPressureHistoryStore()
        given(historyStore).revision.willReturn(0)
        given(historyStore)
            .readings(in: .any).willProduce { _ in
                DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
            }
            .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let locationService = MockLocationService()
        given(locationService).currentLocation().willProduce {
            DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
        }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_440))
        let sealedUnderMissingKey = SingleValueSubject<Void>()
        let sut = LiveReadings(
            readings: PressureReadings { $0.yield(reading) },
            historyStore: historyStore,
            locationService: locationService,
            storedReadings: StoredWeatherReadings(),
            clock: clock
        )
        let expected: [String: Set<Bool>] = ["show": [true], "keep": [true], "sealedUnderMissingKey": [true]]
        var actual: [String: Set<Bool>] = [:]

        let run = Task {
            await sut.run(from: nil) { _ in
                actual["show", default: []].insert(Thread.isMainThread)
            } keep: { _ in
                actual["keep", default: []].insert(Thread.isMainThread)
            } sealedUnderMissingKey: {
                actual["sealedUnderMissingKey", default: []].insert(Thread.isMainThread)
                _ = try? sealedUnderMissingKey.send()
            }
        }
        try await sealedUnderMissingKey.execute()
        run.cancel()
        await run.value

        #expect(actual == expected)
    }
}
