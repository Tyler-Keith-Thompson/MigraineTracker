import Foundation
import MigraineLog
import PressureTimelineModule

/// Where a change to the start of a migraine just added stands on the history screen: nothing asked,
/// the sheet open at a start, the change being saved, or a change that wasn't saved; or the sheet
/// open at the start of a past migraine not added yet.
enum StartChange: Hashable {
    /// No change asked for.
    case closed
    /// The sheet is open for a past migraine "Add a past migraine" adds once saved, its wheel at the
    /// start `backdate` holds, between the bounds it allows.
    case adding(BackdatedStart)
    /// The sheet is open over `entry`, its wheel at the start `backdate` holds, between the bounds
    /// it allows.
    case choosing(MigraineEntry, BackdatedStart)
    /// The start `backdate` holds is being saved on `entry`.
    case saving(MigraineEntry, BackdatedStart)
    /// The change to `entry`'s start wasn't saved; it starts as it did.
    case failed(MigraineEntry)

    /// Whether the sheet shows: while choosing or adding, and while saving.
    var showsSheet: Bool {
        switch self {
        case .adding, .choosing, .saving: true
        case .closed, .failed: false
        }
    }

    /// Whether a change is being saved.
    var isSaving: Bool {
        if case .saving = self { true } else { false }
    }
}
