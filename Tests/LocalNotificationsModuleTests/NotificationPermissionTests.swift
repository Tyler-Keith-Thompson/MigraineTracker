#if canImport(UserNotifications)
    import Testing
    import UserNotifications
    @testable import LocalNotificationsModule

    // The system's own center can't be reached here, as a test process has no app bundle; what its
    // answer amounts to can.
    @Suite
    struct NotificationPermissionTests {
        private static let statuses: [(UNAuthorizationStatus, NotificationPermission)] = [
            (.notDetermined, .undecided),
            (.authorized, .allowed),
            (.provisional, .allowed),
            (.denied, .denied)
        ]

        @Test(arguments: statuses)
        func eachStatusIsThePermissionItAmountsTo(status: UNAuthorizationStatus, expected: NotificationPermission) {
            let actual = NotificationPermission(status)

            #expect(actual == expected)
        }
    }
#endif
