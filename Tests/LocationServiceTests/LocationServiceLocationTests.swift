import Afluent
import DependencyInjection
import LocationService
import Mockable
import Testing

@Suite(.timeLimit(.minutes(1)))
struct LocationServiceLocationTests {
    @Test func anAllowedPersonsLocationComesBackRoundedToTwoDecimalPlaces() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.success(Coordinate(latitude: 51.507_35, longitude: -0.127_76)))
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = Coordinate(latitude: 51.51, longitude: -0.13)

            let sut = Container.locationService()
            let actual = try await sut.currentLocation().execute()

            #expect(actual == expected)
        }
    }

    // Halves exact in binary (0.125, 0.375) pin the tie-break: away from zero, on both sides of it.
    @Test(arguments: [
        (0.125, 0.13),
        (-0.125, -0.13),
        (0.375, 0.38),
        (-0.375, -0.38),
        (0.124_9, 0.12),
        (-0.125_1, -0.13),
        (0.004, 0.0),
        (-0.004, 0.0),
        (0.0, 0.0),
        (90.0, 90.0),
        (-90.0, -90.0),
        (179.996, 180.0),
        (-180.0, -180.0)
    ])
    func eachDegreeIsRoundedToTheNearestHundredth(degrees: Double, expectedDegrees: Double) async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.success(Coordinate(latitude: degrees, longitude: degrees)))
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = Coordinate(latitude: expectedDegrees, longitude: expectedDegrees)

            let sut = Container.locationService()
            let actual = try await sut.currentLocation().execute()

            #expect(actual == expected)
        }
    }

    @Test func theLatitudeAndLongitudeAreRoundedEachOnItsOwn() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.success(Coordinate(latitude: 40.712_8, longitude: -74.006_0)))
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = Coordinate(latitude: 40.71, longitude: -74.01)

            let sut = Container.locationService()
            let actual = try await sut.currentLocation().execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [LocationAuthorizationStatus.notDetermined, .restricted, .denied])
    func withoutPermissionTheLocationThrowsNotAuthorizedWithoutAsking(status: LocationAuthorizationStatus) async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(status)
            // Reached only by a service that looks anyway; it then finds a location.
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.success(Coordinate(latitude: 1, longitude: 1)))
                    continuation.finish()
                }
            }
            given(manager).requestWhenInUseAuthorization().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.authorizedWhenInUse)
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = LocationError.notAuthorized

            let sut = Container.locationService()
            var actual: LocationError?
            do {
                _ = try await sut.currentLocation().execute()
            } catch {
                actual = error as? LocationError
            }

            #expect(actual == expected)
            verify(manager).requestLocation().called(.never)
            verify(manager).requestWhenInUseAuthorization().called(.never)
        }
    }

    @Test(arguments: [LocationError.unavailable, .notAuthorized])
    func aLocationTheManagerCannotFindThrowsItsError(error: LocationError) async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.failure(error))
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = error

            let sut = Container.locationService()
            var actual: LocationError?
            do {
                _ = try await sut.currentLocation().execute()
            } catch {
                actual = error as? LocationError
            }

            #expect(actual == expected)
        }
    }

    @Test func aRequestThatEndsWithNoLocationThrowsUnavailable() async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = LocationError.unavailable

            let sut = Container.locationService()
            var actual: LocationError?
            do {
                _ = try await sut.currentLocation().execute()
            } catch {
                actual = error as? LocationError
            }

            #expect(actual == expected)
        }
    }

    @Test func onlyTheFirstLocationIsTaken() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).requestLocation().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.success(Coordinate(latitude: 10, longitude: 20)))
                    continuation.yield(.failure(.unavailable))
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }
            let expected = Coordinate(latitude: 10, longitude: 20)

            let sut = Container.locationService()
            let actual = try await sut.currentLocation().execute()

            #expect(actual == expected)
        }
    }

    @Test func lookingStartsNothingUntilTheWorkIsExecuted() {
        withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            _ = sut.currentLocation()

            verify(manager).requestLocation().called(.never)
        }
    }

    @Test func cancellingTheLookupBeforeALocationArrivesThrowsCancellationError() async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            // The gate opens once the service has asked, so the test cancels a lookup under way; no
            // location ever arrives.
            let (asked, ask) = AsyncStream.makeStream(of: Void.self)
            given(manager).requestLocation().willProduce {
                ask.yield()
                return AsyncStream { _ in }
            }
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            let work = sut.currentLocation()
            let task = Task { try await work.execute() }
            var gate = asked.makeAsyncIterator()
            await gate.next()
            task.cancel()
            let actual = await task.result

            #expect(throws: CancellationError.self) { try actual.get() }
        }
    }

    @Test func aFailureAlreadyBufferedWhenTheLookupIsCancelledThrowsCancellationError() async {
        await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            // The caller goes away as the lookup starts, and Core Location's failure is already
            // waiting in the stream.
            given(manager).requestLocation().willProduce {
                withUnsafeCurrentTask { $0?.cancel() }
                return AsyncStream { continuation in
                    continuation.yield(.failure(.unavailable))
                    continuation.finish()
                }
            }
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            let actual = await Task { try await sut.currentLocation().execute() }.result

            #expect(throws: CancellationError.self) { try actual.get() }
        }
    }
}
