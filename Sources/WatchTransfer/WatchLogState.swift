import MigraineLog

// The watch's twin of the home screen's MigraineLogState, repeated rather than shared: that one is
// internal to HomeFeature, which builds for iOS alone, and the watch's ends in sending, where the
// iPhone's ends in Health.
/// Where logging pain on the watch stands: a case for each thing its button and words can show,
/// each after a tap holding the entry the words are about.
public enum WatchLogState: Sendable, Hashable {
    /// Nothing logged since the screen appeared; the button is on.
    case ready
    /// The entry is being saved on the watch; the button is off, so a second tap logs nothing.
    case saving(MigraineEntry)
    /// The entry was saved on the watch; Undo shows until its time runs out, and the iPhone doesn't
    /// get it before then.
    case logged(MigraineEntry)
    /// Undo's time ran out, so the entry is on its way to the iPhone.
    case kept(MigraineEntry)
    /// Undo was tapped and the entry is being removed from the watch; both buttons are off.
    case removing(MigraineEntry)
    /// The entry was removed, and the iPhone never got it.
    case removed(MigraineEntry)
    /// The entry couldn't be removed from the watch, so it will reach the iPhone, where History can
    /// delete it.
    case notRemoved(MigraineEntry)
    /// The entry couldn't be saved; the button is on to try again.
    case failed(MigraineEntry)

    /// How long Undo shows after a migraine is logged.
    public static let undoTime = Duration.seconds(10)

    /// Whether an entry is being saved or removed, which turns the buttons off.
    public var isBusy: Bool {
        switch self {
        case .saving, .removing: true
        case .ready, .logged, .kept, .removed, .notRemoved, .failed: false
        }
    }

    /// The entry Undo would remove while it shows, or nil when it doesn't.
    public var undoable: MigraineEntry? {
        switch self {
        case .logged(let entry), .removing(let entry): entry
        case .ready, .saving, .kept, .removed, .notRemoved, .failed: nil
        }
    }

    // Named for the atomic operation it mirrors: work a state started ends after a tap may have
    // moved the screen on, and only the state the work was started for may give way to its outcome.
    /// Replaces this state with `desired` if it is still `expected`, and leaves it as it is otherwise.
    ///
    /// - Parameters:
    ///   - expected: The state the work that ended was started for.
    ///   - desired: The state the work ended in.
    /// - Returns: Whether the state was replaced.
    @discardableResult
    public mutating func compareExchange(expected: WatchLogState, desired: WatchLogState) -> Bool {
        guard self == expected else { return false }
        self = desired
        return true
    }
}
