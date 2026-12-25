import DependencyInjection
import Foundation
import Mockable

/// How far the watch's recorded movement has been sent to the iPhone, kept between launches.
@Mockable
package protocol MovementBookmark: Sendable {
    /// The start of the first hour not yet sent, or nil before the watch first recorded.
    var hour: Date? { get }

    /// Keeps `hour` as the first one not yet sent.
    ///
    /// - Parameter hour: The start of a whole hour of UTC.
    func move(to hour: Date)
}

struct _MovementBookmark: MovementBookmark {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.movementBookmarkDefaults) var defaults: UserDefaults

    var hour: Date? {
        (defaults.object(forKey: Self.key) as? Double).map(Date.init(timeIntervalSince1970:))
    }

    func move(to hour: Date) {
        defaults.set(hour.timeIntervalSince1970, forKey: Self.key)
    }

    /// The defaults key the hour is kept under, in seconds since 1970.
    static let key = "movementBookmark"
}

extension Container {
    // Unique: the defaults hold the hour, and this holds nothing else.
    /// How far the watch's movement has been sent.
    package static let movementBookmark = Factory { _MovementBookmark() as MovementBookmark }

    // A place in a queue, not what was recorded, so it sits in the app's standard defaults, unsealed.
    /// The defaults the bookmark is kept in.
    package static let movementBookmarkDefaults = Factory { UserDefaults.standard }
}
