import Foundation
import Hunches

/// Where the hunch builder stands: closed, being written, or being kept.
enum HunchEditing: Hashable {
    /// Closed: the section offers to check a hunch.
    case closed
    /// Open, with what is written, and why the last try to keep it didn't, if it didn't.
    case editing(HunchDraft, problem: HunchProblem?)
    /// Keeping `hunch`, made from the draft, which shows meanwhile.
    case saving(HunchDraft, Hunch)

    /// What is written, or `nil` while closed.
    var draft: HunchDraft? {
        switch self {
        case .closed: nil
        case .editing(let draft, _), .saving(let draft, _): draft
        }
    }
}

/// Where deleting a hunch stands: nothing asked, asking to be sure, deleting, or a delete that failed.
enum HunchRemoval: Hashable {
    /// Nothing asked.
    case idle
    /// Asking whether to delete the hunch with this identifier.
    case confirming(UUID)
    /// Deleting the hunch with this identifier.
    case removing(UUID)
    /// Deleting the hunch with this identifier failed.
    case notRemoved(UUID)
}

/// Where the hunch notification's switch stands.
enum HunchAlertStep: Hashable {
    /// Off: no notification goes out.
    case off
    /// Turned on, while the system asks to allow notifications.
    case asking
    /// On, and notifications are allowed.
    case on
    /// On, but the person refused notifications, or the system couldn't tell.
    case refused

    // On at launch reads as on: the permission is the system's, and the risk service checks it each
    // time a notification would go out.
    /// Where the switch starts: on when the person turned it on, off otherwise.
    init(isOn: Bool) {
        self = isOn ? .on : .off
    }

    /// Whether the switch shows on.
    var isOn: Bool {
        self != .off
    }
}
