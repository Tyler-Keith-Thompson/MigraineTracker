# Sources/Announcements

- What a screen has VoiceOver say when words appear after a tap: a @Mockable AnnouncementService (Container.announcementService) whose announce(_:) posts an AccessibilityNotification.Announcement, on the iPhone and the watch, so a test verifies the words
