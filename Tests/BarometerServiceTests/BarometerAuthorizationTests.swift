import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import Synchronization
import Testing

// Core Motion asks for motion access when the barometer first starts, so each test's altimeter
// changes the status it reports as the person answers inside startRelativeAltitudeUpdates, before
// it calls the handler, as Core Motion does.
@Suite(.timeLimit(.minutes(1)))
struct BarometerAuthorizationTests {
    @Test(arguments: [MotionAuthorizationStatus.notDetermined, .restricted, .denied, .authorized])
    func theStatusIsTheAltimeters(status: MotionAuthorizationStatus) {
        withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            given(altimeter).authorizationStatus.willReturn(status)
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = status

            let sut = Container.barometerService()
            let actual = sut.authorizationStatus

            #expect(actual == expected)
        }
    }

    @Test(arguments: [MotionAuthorizationStatus.restricted, .denied, .authorized])
    func aPersonWhoHasAnsweredIsNotAskedAgain(status: MotionAuthorizationStatus) async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(status)
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = status

            let sut = Container.barometerService()
            let actual = try await sut.requestAuthorization().execute()

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    // The barometer fails after its first reading, so a request that read on past the first would
    // end with that failure rather than wait for readings that never come.
    @Test func aPersonWhoAllowsItIsAuthorizedAndTheBarometerStopsAgain() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let status = Mutex(MotionAuthorizationStatus.notDetermined)
            let sample = AltimeterSample(pressure: 101.325, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willProduce { status.withLock { $0 } }
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                status.withLock { $0 = .authorized }
                handler(.success(sample))
                handler(.failure(.unavailable))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = MotionAuthorizationStatus.authorized

            let sut = Container.barometerService()
            let actual = try await sut.requestAuthorization().execute()

            #expect(actual == expected)
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.once)
            verify(updates).stop().called(.once)
        }
    }

    @Test func aPersonWhoRefusesItIsDeniedAndTheBarometerStopsAgain() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let status = Mutex(MotionAuthorizationStatus.notDetermined)
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willProduce { status.withLock { $0 } }
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                status.withLock { $0 = .denied }
                handler(.failure(.notAuthorized))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = MotionAuthorizationStatus.denied

            let sut = Container.barometerService()
            let actual = try await sut.requestAuthorization().execute()

            #expect(actual == expected)
            verify(updates).stop().called(.once)
        }
    }

    // Core Motion won't ask again after such a refusal, so the request mustn't read it as undecided.
    @Test func aRefusalThatLeavesTheStatusUndecidedIsDenied() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.notAuthorized))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }
            let expected = MotionAuthorizationStatus.denied

            let sut = Container.barometerService()
            let actual = try await sut.requestAuthorization().execute()

            #expect(actual == expected)
            verify(updates).stop().called(.once)
        }
    }

    @Test func aDeviceWithNoBarometerThrowsUnavailableWithoutStartingIt() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(false)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()

            await #expect(throws: BarometerError.unavailable) {
                try await sut.requestAuthorization().execute()
            }
            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    @Test func aBarometerThatFailsBeforeAnyAnswerThrowsUnavailable() async {
        await withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                handler(.failure(.unavailable))
                return updates
            }
            given(updates).stop().willReturn()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()

            await #expect(throws: BarometerError.unavailable) {
                try await sut.requestAuthorization().execute()
            }
        }
    }

    @Test func askingStartsNothingUntilTheWorkRuns() {
        withTestContainer {
            Container.barometerService.useProduction()
            let altimeter = MockAltimeter()
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            _ = sut.requestAuthorization()

            verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
        }
    }

    // The person never answers: the altimeter starts and reports nothing, as Core Motion does while
    // its prompt shows.
    @Test func aCallerWhoStopsWaitingGetsCancellationAndTheBarometerStops() async throws {
        try await withTestContainer {
            Container.barometerService.useProduction()
            let started = SingleValueSubject<Void>()
            let stopped = SingleValueSubject<Void>()
            let altimeter = MockAltimeter()
            let updates = MockAltimeterUpdates()
            given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
            given(altimeter).authorizationStatus.willReturn(.notDetermined)
            given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { _ in
                try? started.send()
                return updates
            }
            given(updates).stop().willProduce { try? stopped.send() }
            Container.barometerAltimeter.register { altimeter }
            let deviceModel = MockDeviceModel()
            given(deviceModel).isIPad.willReturn(false)
            Container.barometerDeviceModel.register { deviceModel }

            let sut = Container.barometerService()
            let asking = Task { try await sut.requestAuthorization().execute() }
            try await started.execute()
            asking.cancel()

            await #expect(throws: CancellationError.self) {
                try await asking.value
            }
            try await stopped.execute()
            verify(updates).stop().called(.once)
        }
    }
}
