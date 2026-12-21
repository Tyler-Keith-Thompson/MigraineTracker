import BarometerService
import DependencyInjection
import Foundation
import Mockable
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1)))
struct BarometerServiceTests {
    @Test func aSampleComesThroughAsAReadingWithItsPressureAndTimestamp() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.325, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.success(sample))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                source: .barometer
            )

            let sut = Container.barometerService()
            var iterator = sut.readings().makeAsyncIterator()
            let actual = try await iterator.next()

            #expect(actual == expected)
        }
    }

    @Test func samplesComeThroughInTheOrderTheyArrive() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let samples = [
                AltimeterSample(pressure: 101.1, timestamp: Date(timeIntervalSince1970: 1)),
                AltimeterSample(pressure: 100.9, timestamp: Date(timeIntervalSince1970: 2)),
                AltimeterSample(pressure: 101.4, timestamp: Date(timeIntervalSince1970: 3))
            ]
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                for sample in samples {
                    handler(.success(sample))
                }
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected: [Double] = [101.1, 100.9, 101.4]

            let sut = Container.barometerService()
            var iterator = sut.readings().makeAsyncIterator()
            var actual: [Double] = []
            for _ in expected {
                let reading = try #require(try await iterator.next())
                actual.append(reading.pressure.converted(to: .kilopascals).value)
            }

            #expect(actual == expected)
        }
    }

    @Test(arguments: [true, false])
    func theServiceIsAvailableExactlyWhenTheAltimeterIsAndAskingStartsNothing(expected: Bool) {
        withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(expected)
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            let actual = sut.isAvailable

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
            verify(altimeter).authorizationStatus.called(.never)
        }
    }

    @Test func askingForTheReadingsStartsNothingUntilTheyAreIterated() {
        withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            _ = sut.readings()

            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test func eachIterationStartsUpdatesOfItsOwn() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.0, timestamp: Date(timeIntervalSince1970: 1))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.success(sample))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            let readings = sut.readings()
            var first = readings.makeAsyncIterator()
            var second = readings.makeAsyncIterator()
            _ = try await first.next()
            _ = try await second.next()

            verify(altimeter).startRelativeAltitudeUpdates(.any).called(2)
        }
    }

    @Test func aDeviceWithNoBarometerEndsTheReadingsWithUnavailable() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(false)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            // Reached only by a service that starts the altimeter anyway; its updates then end with
            // the other error.
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.notAuthorized))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expectedError = BarometerError.unavailable
            let expectedReadings: [PressureReading] = []

            let sut = Container.barometerService()
            var actualReadings: [PressureReading] = []
            var actualError: BarometerError?
            do throws(BarometerError) {
                for try await reading in sut.readings() {
                    actualReadings.append(reading)
                }
            } catch {
                actualError = error
            }

            #expect(actualError == expectedError)
            #expect(actualReadings == expectedReadings)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test func noBarometerIsReportedBeforeRefusedMotionAccess() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(false)
            given(altimeter).authorizationStatus.willReturn(.denied)
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = BarometerError.unavailable

            let sut = Container.barometerService()
            var actual: BarometerError?
            do throws(BarometerError) {
                for try await _ in sut.readings() {}
            } catch {
                actual = error
            }

            #expect(actual == expected)
        }
    }

    @Test func refusedMotionAccessEndsTheReadingsWithNotAuthorized() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.denied)
            // Reached only by a service that starts the altimeter anyway; its updates then end with
            // the other error.
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.unavailable))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = BarometerError.notAuthorized

            let sut = Container.barometerService()
            var actual: BarometerError?
            do throws(BarometerError) {
                for try await _ in sut.readings() {}
            } catch {
                actual = error
            }

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test func restrictedMotionAccessEndsTheReadingsWithNotAuthorized() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.restricted)
            // Reached only by a service that starts the altimeter anyway; its updates then end with
            // the other error.
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.unavailable))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = BarometerError.notAuthorized

            let sut = Container.barometerService()
            var actual: BarometerError?
            do throws(BarometerError) {
                for try await _ in sut.readings() {}
            } catch {
                actual = error
            }

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test func undecidedMotionAccessStartsTheUpdatesSoTheSystemCanAsk() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 99.8, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.success(sample))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = PressureReading(
                pressure: Measurement(value: 99.8, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                source: .barometer
            )

            let sut = Container.barometerService()
            var iterator = sut.readings().makeAsyncIterator()
            let actual = try await iterator.next()

            #expect(actual == expected)
        }
    }

    @Test func refusingMotionAccessOnceAskedEndsTheReadingsWithNotAuthorizedAndStopsTheUpdates() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.0, timestamp: Date(timeIntervalSince1970: 1))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.success(sample))
                handler(.failure(.notAuthorized))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expectedError = BarometerError.notAuthorized
            let expectedReadings = [
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1),
                    source: .barometer
                )
            ]

            let sut = Container.barometerService()
            var readings: [PressureReading] = []
            var actual: BarometerError?
            do throws(BarometerError) {
                for try await reading in sut.readings() {
                    readings.append(reading)
                }
            } catch {
                actual = error
            }

            #expect(actual == expectedError)
            #expect(readings == expectedReadings)
            verify(updates).stop().called(.once)
        }
    }

    @Test func anAltimeterFailureDuringTheReadingsEndsThemWithUnavailable() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.unavailable))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = BarometerError.unavailable

            let sut = Container.barometerService()
            var actual: BarometerError?
            do throws(BarometerError) {
                for try await _ in sut.readings() {}
            } catch {
                actual = error
            }

            #expect(actual == expected)
            verify(updates).stop().called(.once)
        }
    }

    // Core Motion holds the handler until the updates stop, and with it the stream the handler
    // finishes; the stub holds it the same way, so the updates can't be stopped by the stream being
    // released. The handler finishes the readings before the start returns the updates.
    @Test func readingsEndedBeforeTheUpdatesAreHandedOverStopThemOnceTheLoopEndsWhileTheAltimeterHoldsItsHandler() async {
        await withTestContainer {
            final class HeldHandler: Sendable {
                let handler = Mutex<(@Sendable (Result<AltimeterSample, BarometerError>) -> Void)?>(nil)
            }
            Container.barometerService.useProduction()
            let held = HeldHandler()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                held.handler.withLock { $0 = handler }
                handler(.failure(.unavailable))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            do throws(BarometerError) {
                for try await _ in sut.readings() {}
            } catch {}

            verify(updates).stop().called(.once)
            held.handler.withLock { $0 = nil }
        }
    }

    @Test func theUpdatesKeepRunningWhileTheReadingsAreRead() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.0, timestamp: Date(timeIntervalSince1970: 1))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.success(sample))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            var iterator = sut.readings().makeAsyncIterator()
            _ = try? await iterator.next()

            verify(updates).stop().called(.never)
            withExtendedLifetime(iterator) {}
        }
    }

    @Test func samplesAfterTheReadingsEndAreDropped() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.0, timestamp: Date(timeIntervalSince1970: 1))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.notAuthorized))
                handler(.success(sample))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected: [PressureReading] = []

            let sut = Container.barometerService()
            var actual: [PressureReading] = []
            do {
                for try await reading in sut.readings() {
                    actual.append(reading)
                }
            } catch {}

            #expect(actual == expected)
        }
    }

    @Test func anIterationCancelledBeforeItStartsNeverStartsTheAltimeter() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            given(altimeter).startRelativeAltitudeUpdates(.any).willReturn(updates)
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected: [PressureReading] = []

            let sut = Container.barometerService()
            let readings = sut.readings()
            // A task added to a cancelled group starts already cancelled, so the iteration begins
            // after cancellation with nothing to wait for.
            let actual = await withTaskGroup(of: [PressureReading].self) { group in
                group.cancelAll()
                group.addTask {
                    var collected: [PressureReading] = []
                    do {
                        for try await reading in readings {
                            collected.append(reading)
                        }
                    } catch {}
                    return collected
                }
                return await group.next() ?? []
            }

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test func cancellingTheReadingsBeforeAnySampleEndsThemWithNoneAndStopsTheUpdates() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            // The gate opens once the updates have started, so the test cancels a running iteration.
            let (started, start) = AsyncStream.makeStream(of: Void.self)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { _ in
                start.yield()
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = 0

            let sut = Container.barometerService()
            let readings = sut.readings()
            let task = Task {
                var count = 0
                for try await _ in readings {
                    count += 1
                }
                return count
            }
            var gate = started.makeAsyncIterator()
            await gate.next()
            task.cancel()
            let actual = try await task.value

            #expect(actual == expected)
            verify(updates).stop().called(.once)
        }
    }

    @Test func leavingTheLoopEarlyStopsTheUpdates() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let samples = [
                AltimeterSample(pressure: 101.1, timestamp: Date(timeIntervalSince1970: 1)),
                AltimeterSample(pressure: 100.9, timestamp: Date(timeIntervalSince1970: 2))
            ]
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                for sample in samples {
                    handler(.success(sample))
                }
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            for try await _ in sut.readings() {
                break
            }

            verify(updates).stop().called(.once)
        }
    }
}
