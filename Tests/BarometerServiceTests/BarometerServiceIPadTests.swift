import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import Synchronization
import Testing

// An iPad with a barometer records it as an iPhone does, each reading marked with the family of
// the device it was taken on, so the history keeps the iPhone's reading of a minute over the iPad's.
// Each altimeter here would give a reading if started.
@Suite(.timeLimit(.minutes(1)))
struct BarometerServiceIPadTests {
    @Test(arguments: [
        (hasBarometer: true, isIPad: false, expected: true),
        (hasBarometer: true, isIPad: true, expected: true),
        (hasBarometer: false, isIPad: false, expected: false),
        (hasBarometer: false, isIPad: true, expected: false)
    ])
    func theServiceIsAvailableWhereverTheHardwareHasABarometer(hasBarometer: Bool, isIPad: Bool, expected: Bool) {
        withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(hasBarometer)
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(isIPad)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            let actual = sut.isAvailable

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test(arguments: [(isIPad: true, expected: DeviceFamily.iPad), (isIPad: false, expected: .iPhone)])
    func eachReadingCarriesTheFamilyOfTheDeviceItWasTakenOn(isIPad: Bool, expected: DeviceFamily) async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let samples = [
                AltimeterSample(pressure: 101.325, timestamp: Date(timeIntervalSince1970: 1_700_000_000)),
                AltimeterSample(pressure: 101.3, timestamp: Date(timeIntervalSince1970: 1_700_000_060))
            ]
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                samples.forEach { handler(.success($0)) }
                handler(.failure(.notAuthorized))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(isIPad)
            Container.barometerDeviceModel.register { deviceModel }
            let expectedReadings = samples.map { sample in
                PressureReading(
                    pressure: Measurement(value: sample.pressure, unit: .kilopascals),
                    timestamp: sample.timestamp,
                    source: .barometer,
                    deviceFamily: expected
                )
            }

            let sut = Container.barometerService()
            var actual: [PressureReading] = []
            do throws(BarometerError) {
                for try await reading in sut.readings() {
                    actual.append(reading)
                }
            } catch {
                // The refusal after the samples ends them.
            }

            #expect(actual == expectedReadings)
            #expect(actual.map(\.deviceFamily) == [expected, expected])
        }
    }

    // Undecided, an iPad with a barometer starts it to ask, as an iPhone does.
    @Test func anIPadWithABarometerIsAskedForMotionAccess() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.325, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            let status = Mutex(MotionAuthorizationStatus.notDetermined)
            given(altimeter).authorizationStatus.willProduce { status.withLock { $0 } }
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                status.withLock { $0 = .authorized }
                handler(.success(sample))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(true)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = MotionAuthorizationStatus.authorized

            let sut = Container.barometerService()
            let actual = try await sut.requestAuthorization().execute()

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.once)
        }
    }
}
