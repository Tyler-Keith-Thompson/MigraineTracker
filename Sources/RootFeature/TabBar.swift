import SwiftUI

/// The bar along the bottom of the app: four large buttons, Home, History, Insights and Settings,
/// each a quarter of its width, the one showing marked.
///
/// Its text grows with Dynamic Type until the four names no longer fit side by side at one width;
/// past that it stays at the largest size at which they do, and a long press shows a name larger.
struct TabBar: View {
    /// The screen showing, which a tap changes.
    @Binding var selection: Screen
    // Four buttons share a narrow phone's width, so the gaps stay small.
    private let spacing: CGFloat = 4

    var body: some View {
        // Four equal buttons side by side keep the bar shallow and each button easy to hit; at the
        // largest text sizes a name would no longer fit its quarter, so the bar takes the largest of
        // these sizes at which all four do, rather than break a name across lines.
        ViewThatFits(in: .horizontal) {
            buttons
            buttons.dynamicTypeSize(...DynamicTypeSize.accessibility2)
            buttons.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            buttons.dynamicTypeSize(...DynamicTypeSize.large)
            buttons.dynamicTypeSize(...DynamicTypeSize.xSmall)
        }
        .padding(spacing)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
        // A named group rather than the tab bar trait: under that trait UIKit makes the icon and
        // the name in each button buttons of their own, so each screen's button would be found
        // more than once.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screens")
    }

    private var buttons: some View {
        EqualWidthHStack(spacing: spacing) {
            ForEach(Screen.allCases, id: \.self) { screen in
                TabBarButton(screen: screen, isSelected: screen == selection) {
                    selection = screen
                }
            }
        }
    }
}
