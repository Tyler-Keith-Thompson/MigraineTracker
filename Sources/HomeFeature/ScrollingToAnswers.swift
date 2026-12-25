import MigraineLogging
import SwiftUI

extension HomeView {
    /// The identifier of the top of what scrolls, which the words after a tap open.
    static let topID = "top"
    /// The identifier the panel for another kind scrolls into sight by.
    static let painKindPickerID = "painKindPicker"
}

extension View {
    /// Brings what answers a tap into sight at the top of what scrolls: the words about an entry, and
    /// the panel for another kind of pain as it opens.
    ///
    /// - Parameters:
    ///   - logState: Where logging stands, whose answers to a tap scroll to `HomeView.topID`.
    ///   - isPicking: Whether the panel for another kind is open, `HomeView.painKindPickerID`.
    ///   - scroller: What scrolls.
    ///   - reduceMotion: Whether to go there at once rather than scroll.
    /// - Returns: The view, scrolled as they appear.
    func scrollingToAnswers(
        of logState: MigraineLogState,
        isPicking: Bool,
        with scroller: ScrollViewProxy,
        reduceMotion: Bool
    ) -> some View {
        // The words appear at the top of what scrolls; a person who had scrolled down to the time of
        // the reading is brought back up to them, margin and all, and to Undo where it is below them, and a screen
        // already at its top stays put. Not when Undo's time runs out, which changes nothing the
        // person reads.
        onChange(of: logState) {
            guard logState.answersATap else { return }
            withAnimation(reduceMotion ? nil : .smooth) {
                scroller.scrollTo(HomeView.topID, anchor: .top)
            }
        }
        // The panel opens at the top of what scrolls, out of sight of a person scrolled down.
        .onChange(of: isPicking) {
            guard isPicking else { return }
            withAnimation(reduceMotion ? nil : .smooth) {
                scroller.scrollTo(HomeView.painKindPickerID, anchor: .top)
            }
        }
    }
}
