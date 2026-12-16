import Afluent
import DependencyInjection
import LocationService
import Mockable
import Testing

@Suite(.timeLimit(.minutes(1)))
struct LocationServiceAuthorizationTests {
    @Test(arguments: [
        LocationAuthorizationStatus.notDetermined,
        .restricted,
        .denied,
        .authorizedWhenInUse
    ])
    func theServiceReportsTheAuthorizationTheManagerReports(status: LocationAuthorizationStatus) async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(status)
            Container.locationServiceManager.register { manager }
            let expected = status

            let sut = Container.locationService()
            let actual = await sut.authorizationStatus

            #expect(actual == expected)
        }
    }

    @Test func anUndecidedPersonIsAskedAndTheirYesIsTheResult() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.notDetermined)
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.notDetermined)
                    continuation.yield(.authorizedWhenInUse)
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = LocationAuthorizationStatus.authorizedWhenInUse

            let sut = Container.locationService()
            let actual = try await sut.requestWhenInUseAuthorization().execute()

            #expect(actual == expected)
            verify(manager).requestWhenInUseAuthorization().called(.once)
        }
    }

    @Test func anUndecidedPersonWhoSaysNoGivesDenied() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.notDetermined)
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.notDetermined)
                    continuation.yield(.denied)
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = LocationAuthorizationStatus.denied

            let sut = Container.locationService()
            let actual = try await sut.requestWhenInUseAuthorization().execute()

            #expect(actual == expected)
        }
    }

    @Test func theFirstDecidedStatusIsTheAnswerAndLaterOnesAreIgnored() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.notDetermined)
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.notDetermined)
                    continuation.yield(.restricted)
                    continuation.yield(.authorizedWhenInUse)
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = LocationAuthorizationStatus.restricted

            let sut = Container.locationService()
            let actual = try await sut.requestWhenInUseAuthorization().execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [LocationAuthorizationStatus.restricted, .denied, .authorizedWhenInUse])
    func aPersonWhoHasAnsweredIsNotAskedAgain(status: LocationAuthorizationStatus) async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(status)
            // Reached only by a service that asks anyway; it then gives a different answer.
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(status == .denied ? .authorizedWhenInUse : .denied)
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = status

            let sut = Container.locationService()
            let actual = try await sut.requestWhenInUseAuthorization().execute()

            #expect(actual == expected)
            verify(manager).requestWhenInUseAuthorization().called(.never)
        }
    }

    @Test func requestsThatEndWithoutAnAnswerGiveTheStatusThen() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager)
                .authorizationStatus.willReturn(.notDetermined)
                .authorizationStatus.willReturn(.denied)
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.notDetermined)
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = LocationAuthorizationStatus.denied

            let sut = Container.locationService()
            let actual = try await sut.requestWhenInUseAuthorization().execute()

            #expect(actual == expected)
        }
    }

    @Test func askingStartsNothingUntilTheWorkIsExecuted() {
        withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.notDetermined)
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            _ = sut.requestWhenInUseAuthorization()

            verify(manager).requestWhenInUseAuthorization().called(.never)
        }
    }

    @Test func cancellingTheRequestBeforeThePersonAnswersThrowsCancellationError() async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.notDetermined)
            // The gate opens once the service has asked, so the test cancels a request under way;
            // the person never answers.
            let (asked, ask) = AsyncStream.makeStream(of: Void.self)
            given(manager).requestWhenInUseAuthorization().willProduce {
                ask.yield()
                return AsyncStream { continuation in
                    continuation.yield(.notDetermined)
                }
            }
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            let work = sut.requestWhenInUseAuthorization()
            let task = Task { try await work.execute() }
            var gate = asked.makeAsyncIterator()
            await gate.next()
            task.cancel()
            let actual = await task.result

            #expect(throws: CancellationError.self) { try actual.get() }
        }
    }

    @Test func aRequestCancelledWhileTheStatusIsReadAsksNothing() async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            // The caller goes away while the service reads the status: the read cancels the task
            // the work runs in, then reports the person undecided.
            given(manager).authorizationStatus.willProduce {
                withUnsafeCurrentTask { $0?.cancel() }
                return .notDetermined
            }
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.authorizedWhenInUse)
                }
            }
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            let actual = await Task { try await sut.requestWhenInUseAuthorization().execute() }.result

            #expect(throws: CancellationError.self) { try actual.get() }
            verify(manager).requestWhenInUseAuthorization().called(.never)
        }
    }
}
