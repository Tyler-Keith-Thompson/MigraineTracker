import Afluent
import DependencyInjection
import LocationService
import Testing

// The tests run on a Mac and in the iOS simulator. The Mac has the stand-in manager, which allows
// no location. In the simulator the test host has never been asked for the location, and its
// Info.plist has no usage description, so Core Location never shows the prompt there.
@Suite(.timeLimit(.minutes(1)))
struct LocationManagerTests {
    #if os(iOS)
    @Test func theProductionManagerReportsTheTestHostUndecided() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()
            let expected = LocationAuthorizationStatus.notDetermined

            let sut = Container.locationServiceManager()
            let actual = await sut.authorizationStatus

            #expect(actual == expected)
        }
    }

    @Test func theProductionManagersRequestReportsTheUndecidedStatusFirst() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()
            let expected: LocationAuthorizationStatus? = .notDetermined

            let sut = Container.locationServiceManager()
            var statuses = await sut.requestWhenInUseAuthorization().makeAsyncIterator()
            let actual = await statuses.next()

            #expect(actual == expected)
        }
    }

    @Test func theProductionManagerAskedForALocationWithoutPermissionReportsNotAuthorized() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()
            let expected: [Result<Coordinate, LocationError>] = [.failure(.notAuthorized)]

            let sut = Container.locationServiceManager()
            var actual: [Result<Coordinate, LocationError>] = []
            for await location in await sut.requestLocation() {
                actual.append(location)
            }

            #expect(actual == expected)
        }
    }

    @Test func theProductionManagerHasNoLastLocationInATestHostNeverLocated() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()

            let sut = Container.locationServiceManager()
            let actual = await sut.lastLocation

            #expect(actual == nil)
        }
    }
    #else
    @Test func theStandInManagerHasNoLastLocation() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()

            let sut = Container.locationServiceManager()
            let actual = await sut.lastLocation

            #expect(actual == nil)
        }
    }

    @Test func theStandInManagerReportsRestricted() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()
            let expected = LocationAuthorizationStatus.restricted

            let sut = Container.locationServiceManager()
            let actual = await sut.authorizationStatus

            #expect(actual == expected)
        }
    }

    @Test func theStandInManagersRequestReportsRestrictedThenEnds() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()
            let expected: [LocationAuthorizationStatus] = [.restricted]

            let sut = Container.locationServiceManager()
            var actual: [LocationAuthorizationStatus] = []
            for await status in await sut.requestWhenInUseAuthorization() {
                actual.append(status)
            }

            #expect(actual == expected)
        }
    }

    @Test func theStandInManagerFindsNoLocation() async {
        await withTestContainer {
            Container.locationServiceManager.useProduction()
            let expected: [Result<Coordinate, LocationError>] = [.failure(.notAuthorized)]

            let sut = Container.locationServiceManager()
            var actual: [Result<Coordinate, LocationError>] = []
            for await location in await sut.requestLocation() {
                actual.append(location)
            }

            #expect(actual == expected)
        }
    }

    @Test func theProductionServiceAskingWithTheStandInGivesRestricted() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            Container.locationServiceManager.useProduction()
            let expected = LocationAuthorizationStatus.restricted

            let sut = Container.locationService()
            let actual = try await sut.requestWhenInUseAuthorization().execute()

            #expect(actual == expected)
        }
    }
    #endif

    @Test func theProductionServiceThrowsNotAuthorizedWhereTheTestsRun() async {
        await withTestContainer {
            Container.locationService.useProduction()
            Container.locationServiceManager.useProduction()
            let expected = LocationError.notAuthorized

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
}
