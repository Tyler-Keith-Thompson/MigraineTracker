import BarometerService
import DependencyInjection
import Testing

// The tests run on a Mac, on Linux and in the watchOS simulator, none of which has a barometer, so
// the production altimeter reports none there. A device would have one. The iOS simulator would
// take the same Core Motion branch as the watch's, so it doesn't run them (SIMULATOR_TESTS).
#if !(os(iOS) || os(watchOS)) || targetEnvironment(simulator)
@Suite(.timeLimit(.minutes(1)))
struct AltimeterTests {
    @Test func theProductionAltimeterReportsNoBarometerWhereTheTestsRun() {
        withTestContainer {
            Container.barometerAltimeter.useProduction()
            let expected = false

            let sut = Container.barometerAltimeter()
            let actual = sut.isRelativeAltitudeAvailable

            #expect(actual == expected)
        }
    }

    // A Mac's model identifier, and a simulator's, names its processor ("arm64"), not an iPad, and
    // none of them runs the tests as an iPad app on a Mac.
    @Test func theProductionDeviceModelIsNoIPadWhereTheTestsRun() {
        withTestContainer {
            Container.barometerDeviceModel.useProduction()
            let expected = false

            let sut = Container.barometerDeviceModel()
            let actual = sut.isIPad

            #expect(actual == expected)
        }
    }

    // The simulator's CMAltimeter may never call its handler when started, so this runs where the
    // stand-in conformer is the production one.
    #if !os(iOS) && !os(watchOS)
    @Test func theProductionAltimeterStartedWithoutABarometerReportsUnavailable() async {
        await withTestContainer {
            Container.barometerAltimeter.useProduction()
            let (updatesReceived, received) = AsyncStream.makeStream(of: Result<AltimeterSample, BarometerError>.self)
            let expected = Result<AltimeterSample, BarometerError>.failure(.unavailable)

            let sut = Container.barometerAltimeter()
            let updates = sut.startRelativeAltitudeUpdates { update in
                received.yield(update)
            }
            var iterator = updatesReceived.makeAsyncIterator()
            let actual = await iterator.next()
            updates.stop()

            #expect(actual == expected)
        }
    }
    #endif

    @Test func theProductionServiceEndsWithUnavailableWhereTheTestsRun() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            Container.barometerAltimeter.useProduction()
            Container.barometerDeviceModel.useProduction()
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
}
#endif
