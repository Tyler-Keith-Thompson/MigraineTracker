# Sources/LocalNotificationsModule

- The device's own notifications, the same in both apps: a @Mockable package seam LocalNotifications (Container.localNotifications, _LocalNotifications over UNUserNotificationCenter) that reads the permission, asks with the system's sheet (requestPermission()), takes the provisional permission, which shows no sheet (requestProvisionalPermission(), the watch's alone), and posts a LocalNotification at once (LocalNotificationsError.cannotPost when the system refuses it);
- NotificationPermission (undecided, allowed, a provisional one too, or denied)
