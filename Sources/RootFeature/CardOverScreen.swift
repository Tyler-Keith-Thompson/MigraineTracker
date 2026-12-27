import SwiftUI

/// A card, the screen under it and the bar under both, in a column that never grows past the height it
/// is offered: the card as tall as it asks to be, up to half of what the bar leaves and never into the
/// height the screen can't do without, its pinned buttons' among it.
///
/// Where the screen can't do without any of it, as Home can't on an iPhone held sideways at the largest
/// text sizes, the card has no height until the person goes to another screen or turns the iPhone. At
/// those sizes a card with an entry still to save shows in the screen's place instead
/// (``LostMigrainesCover``), so only one that says an entry was saved goes unseen, which VoiceOver says.
///
/// Takes exactly three subviews, in that order. The card must take the height it is offered, scrolling
/// when that is less than it needs.
struct CardOverScreen: Layout {
    // A stack rather than this offers the card half whatever the screen needs, which at the largest text
    // sizes pushed the bar off the bottom of an iPad.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard subviews.count == 3 else { return }
        let card = subviews[0]
        let screen = subviews[1]
        let bar = subviews[2]
        let barHeight = bar.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        let left = max(bounds.height - barHeight, 0)
        let needed = screen.sizeThatFits(ProposedViewSize(width: bounds.width, height: 0)).height
        let offered = max(min(left / 2, left - needed), 0)
        let cardHeight = min(card.sizeThatFits(ProposedViewSize(width: bounds.width, height: offered)).height, offered)
        let screenHeight = left - cardHeight
        card.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: cardHeight))
        screen.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + cardHeight),
            proposal: ProposedViewSize(width: bounds.width, height: screenHeight)
        )
        bar.place(at: CGPoint(x: bounds.minX, y: bounds.maxY - barHeight), proposal: ProposedViewSize(width: bounds.width, height: barHeight))
    }
}
