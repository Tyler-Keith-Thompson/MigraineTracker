import BarometerService
import DependencyInjection
import Foundation
import HistoryBackfill
import Testing

@Suite(.timeLimit(.minutes(1)))
struct StoredWeatherReadingsTests {
    @Test func aSubscriberGetsEachFillsReadingsInTheOrderSent() async throws {
        let first = [
            PressureReading(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_426_000),
                source: .weather
            )
        ]
        let second = [
            PressureReading(
                pressure: Measurement(value: 1_011, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_429_600),
                source: .weather
            )
        ]
        let sut = StoredWeatherReadings()
        let subscription = sut.subscription()

        sut.send(first)
        sut.send(second)

        let actualFirst = try await subscription.next()
        let actualSecond = try await subscription.next()
        #expect(actualFirst == first)
        #expect(actualSecond == second)
    }

    @Test func aFillThatStoredNothingSendsNothing() async throws {
        let reading = [
            PressureReading(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_426_000),
                source: .weather
            )
        ]
        let sut = StoredWeatherReadings()
        let subscription = sut.subscription()

        sut.send([])
        sut.send(reading)

        let actual = try await subscription.next()
        #expect(actual == reading)
    }

    @Test func aSubscriberMissesWhatWasSentBeforeItSubscribed() async throws {
        let early = [
            PressureReading(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_426_000),
                source: .weather
            )
        ]
        let late = [
            PressureReading(
                pressure: Measurement(value: 1_011, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_429_600),
                source: .weather
            )
        ]
        let sut = StoredWeatherReadings()
        sut.send(early)
        let subscription = sut.subscription()

        sut.send(late)

        let actual = try await subscription.next()
        #expect(actual == late)
    }

    @Test func everyResolutionOfTheFeedIsTheSameFeed() async throws {
        try await withTestContainer {
            Container.storedWeatherReadings.useProduction()
            let reading = [
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_426_000),
                    source: .weather
                )
            ]
            let subscription = Container.storedWeatherReadings().subscription()

            Container.storedWeatherReadings().send(reading)

            let actual = try await subscription.next()
            #expect(actual == reading)
        }
    }
}
