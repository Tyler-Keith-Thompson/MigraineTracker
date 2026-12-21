import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import Testing

// An iPad never records its barometer, which would read another place than the iPhone's series the
// devices share: the service treats it as a device with none, whatever its hardware has. Each
// altimeter here has a barometer and would give a reading if started.
@Suite(.timeLimit(.minutes(1)))
struct BarometerServiceIPadTests {
    @Test(arguments: [
        (hasBarometer: true, isIPad: false, expected: true),
        (hasBarometer: true, isIPad: true, expected: false),
        (hasBarometer: false, isIPad: false, expected: false),
        (hasBarometer: false, isIPad: true, expected: false)
    ])
    func theServiceIsAvailableOnlyWithABarometerOnADeviceThatIsNoIPad(hasBarometer: Bool, isIPad: Bool, expected: Bool) {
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

    @Test func anIPadWithABarometerEndsTheReadingsWithUnavailableBeforeTheFirstAndStartsNothing() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.325, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.authorized)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.success(sample))
                handler(.failure(.notAuthorized))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(true)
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

    // Undecided, an iPhone would start the barometer to ask; an iPad asks nothing and says it has
    // no barometer, as one without does.
    @Test func anIPadWithABarometerIsNeverAskedForMotionAccess() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let sample = AltimeterSample(pressure: 101.325, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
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
            given(deviceModel).isIPad.willReturn(true)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = BarometerError.unavailable

            let sut = Container.barometerService()
            var actual: (any Error)?
            do {
                _ = try await sut.requestAuthorization().execute()
            } catch {
                actual = error
            }

            #expect(actual as? BarometerError == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }
}
