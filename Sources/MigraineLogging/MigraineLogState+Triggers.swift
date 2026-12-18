import MigraineLog

// Apart from the state's own file, whose planted bugs count the occurrences of what it holds.
extension MigraineLogState {
    /// The entry just logged whose triggers the screen offers: saved and offered for Undo, or kept
    /// once Undo's time ran out; nil in every other state.
    public var taggable: MigraineEntry? {
        switch self {
        case .logged(let entry), .kept(let entry):
            return entry
        case .ready, .saving, .removing, .removed, .notRemoved, .failed:
            return nil
        }
    }
}
