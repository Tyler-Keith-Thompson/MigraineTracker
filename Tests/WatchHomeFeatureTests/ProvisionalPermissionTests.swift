#if os(watchOS)
    import Afluent
    import DependencyInjection
    import LocalNotificationsModule
    import Testing

    // The system's own notification center, which only a hosted test has: a request with a sheet would
    // wait for an answer no one gives here, so these also show that none appears.
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct ProvisionalPermissionTests {
        @Test func theWatchGivesTheProvisionalPermissionWithoutASheetAndShowsANotificationUnderIt() async throws {
            try await withTestContainer {
                Container.localNotifications.useProduction()
                let notification = LocalNotification(identifier: "provisional", title: "Title", body: "Body")
                let expected = NotificationPermission.allowed

                let sut = Container.localNotifications()
                let actual = try await sut.requestProvisionalPermission().execute()
                try await sut.post(notification).execute()

                #expect(actual == expected)
            }
        }
    }
#endif
