/// Where starting a new history stands on the home screen: offered once the history or the log holds
/// records under a key this device doesn't hold and no key is coming for them, then asked about,
/// then done.
enum StartOverState: Hashable {
    /// Nothing to offer, or not known yet: the screen shows nothing of it.
    case unneeded
    /// A store failed in a way a missing key would explain: both stores are asked whether they hold
    /// records under a missing key, and when one does, key sharing runs a pass and they are asked
    /// again. The screen shows nothing yet.
    case checking
    /// The earlier history can't be opened here and no key is coming: the screen says so, with the
    /// button that starts a new history.
    case offered
    /// The person tapped it: the screen asks once more, as it removes what can't be opened.
    case confirming
    /// The person confirmed: the records are being removed and a new key made.
    case startingOver
    /// Starting over failed: the screen says so and offers to try again.
    case failed
    /// A new history has started: the screen says so until it goes.
    case started

    /// Whether the screen shows the panel.
    var isShown: Bool {
        switch self {
        case .unneeded, .checking: false
        case .offered, .confirming, .startingOver, .failed, .started: true
        }
    }
}
