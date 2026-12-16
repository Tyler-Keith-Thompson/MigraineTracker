import Afluent
import DependencyInjection
import LocationService
import Mockable
import Testing

@Suite(.timeLimit(.minutes(1)))
struct LocationServiceLastKnownLocationTests {
    @Test func anAllowedPersonsLastLocationComesBackRoundedToTwoDecimalPlaces() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).lastLocation.willReturn(Coordinate(latitude: 39.739_2, longitude: -104.984_7))
            Container.locationServiceManager.register { manager }
            let expected = Coordinate(latitude: 39.74, longitude: -104.98)

            let sut = Container.locationService()
            let actual = try await sut.lastKnownLocation().execute()

            #expect(actual == expected)
        }
    }

    // Halves exact in binary pin the tie-break, away from zero, on each coordinate on its own.
    @Test func eachDegreeOfTheLastLocationIsRoundedOnItsOwnAwayFromZero() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).lastLocation.willReturn(Coordinate(latitude: 0.125, longitude: -0.375))
            Container.locationServiceManager.register { manager }
            let expected = Coordinate(latitude: 0.13, longitude: -0.38)

            let sut = Container.locationService()
            let actual = try await sut.lastKnownLocation().execute()

            #expect(actual == expected)
        }
    }

    @Test func withNoLocationFoundYetThereIsNoLastLocation() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).lastLocation.willReturn(nil)
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            let actual = try await sut.lastKnownLocation().execute()

            #expect(actual == nil)
        }
    }

    @Test(arguments: [LocationAuthorizationStatus.notDetermined, .restricted, .denied])
    func withoutPermissionThereIsNoLastLocationAndCoreLocationIsNotAsked(status: LocationAuthorizationStatus) async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(status)
            given(manager).lastLocation.willReturn(Coordinate(latitude: 39.74, longitude: -104.98))
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            let actual = try await sut.lastKnownLocation().execute()

            #expect(actual == nil)
            verify(manager).lastLocation.called(.never)
        }
    }

    @Test func askingForTheLastLocationNeverStartsLocationServicesOrAsksThePerson() async throws {
        try await withTestContainer {
            Container.locationService.useProduction()
            let manager = MockLocationManager()
            given(manager).authorizationStatus.willReturn(.authorizedWhenInUse)
            given(manager).lastLocation.willReturn(Coordinate(latitude: 39.74, longitude: -104.98))
            Container.locationServiceManager.register { manager }

            let sut = Container.locationService()
            _ = try await sut.lastKnownLocation().execute()

            verify(manager).requestLocation().called(.never)
            verify(manager).requestWhenInUseAuthorization().called(.never)
        }
    }
}
