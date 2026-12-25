import PressureTimelineModule

// Its own type rather than a second piece of the screen's state: the start and where it was added
// from change together, at each add, so one value can't name one add's start and another's origin.
/// The migraine just added on the history screen: its start and the range Change time moves it in,
/// and where it was added from, which says where the callout about it stands.
struct AddedMigraine: Hashable {
    /// Where a migraine was added from.
    enum Origin: Hashable {
        /// "Add a migraine here" at a moment on a chart, or the chart's VoiceOver action; its callout
        /// stands over the chart, where the moment's was.
        case chartMoment
        /// "Add a past migraine", given a date and time; its callout stands under that button.
        case dateAndTime
    }

    /// The start chosen, and the starts Change time allows.
    var start: BackdatedStart
    /// Where it was added from.
    let origin: Origin
}
