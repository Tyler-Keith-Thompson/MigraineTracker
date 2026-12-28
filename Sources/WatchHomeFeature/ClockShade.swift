import SwiftUI

// Black, as the watch's own background is, over the strip the clock stands in, so nothing scrolled there
// overprints it. A NavigationStack fades that strip itself, but costs a line's height: the title it must
// have for VoiceOver takes one, drawn or not, and hiding its bar takes the fade away.
/// What hides a screen's content where it scrolls under the clock, laid over its top edge.
struct ClockShade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.85),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea(.container, edges: .top)
        .frame(height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
