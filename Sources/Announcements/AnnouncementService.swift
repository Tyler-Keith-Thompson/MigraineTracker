import Accessibility
import DependencyInjection
import Foundation
import Mockable

// A seam because VoiceOver gives nothing back: whether a screen said what happened can only be
// pinned where it asks for it. One module for the iPhone's screens and the watch's, which share no
// module that draws.
/// Has VoiceOver say words that appear on a screen after a tap, which a person who can't see them
/// would otherwise have to go looking for.
@Mockable
public protocol AnnouncementService: Sendable {
    /// Has VoiceOver say `words` now; does nothing while VoiceOver is off.
    ///
    /// - Parameter words: What the screen shows, as a person would read it.
    func announce(_ words: String)
}

struct _AnnouncementService: AnnouncementService {
    func announce(_ words: String) {
        // High priority: VoiceOver's focus can move at the same moment, as when a question closes, and
        // what it says of the new focus would otherwise cut the words off.
        var announcement = AttributedString(words)
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

extension Container {
    // Unique: the service holds nothing, so each resolution may as well make its own.
    /// What has VoiceOver say the words a tap ends in: the system's announcements.
    public static let announcementService = Factory { _AnnouncementService() as AnnouncementService }
}
