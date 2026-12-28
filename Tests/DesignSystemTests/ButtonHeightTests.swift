import SwiftUI
import Testing
import UIKit
@testable import DesignSystem

// Each control is offered no height at all, less than any layout would leave it, so what is measured
// is the least it can be. The accessibility sizes need no case: every least height grows with the text.
@MainActor
@Suite(.serialized)
struct ButtonHeightTests {
    enum Control: CaseIterable {
        case primary
        case confirming
        case secondary
        case compact
        case destructive
        case choice
        case text
        case leadingText
        case destructiveText
        case icon
        case disclosure

        @MainActor @ViewBuilder var view: some View {
            switch self {
            case .primary: Button("Save") {}.buttonStyle(.primary)
            case .confirming: Button("Saved") {}.buttonStyle(.primary(isConfirming: true))
            case .secondary: Button("Not now") {}.buttonStyle(.secondary)
            case .compact: Button("Undo") {}.buttonStyle(.compact)
            case .destructive: Button("Delete") {}.buttonStyle(.destructive)
            case .choice: Button("Headache") {}.buttonStyle(.choice(isSelected: false))
            case .text: Button("Cancel") {}.buttonStyle(.text)
            case .leadingText: Button("Edit") {}.buttonStyle(.leadingText)
            case .destructiveText: Button("Delete") {}.buttonStyle(.destructiveText)
            case .icon: Button {} label: { Image(systemName: "xmark") }.buttonStyle(.icon)
            case .disclosure:
                Disclosure(isExpanded: .constant(false), identifier: "details") {
                    EmptyView()
                } label: {
                    Text("Details")
                }
            }
        }
    }

    @Test(
        "No button gets less than 44 points of height, whatever the text size",
        arguments: Control.allCases,
        [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func noButtonGetsLessThan44Points(control: Control, textSize: DynamicTypeSize) {
        let sut = UIHostingController(rootView: control.view.dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: CGSize(width: 335, height: 0))

        #expect(actual.height >= 44)
    }

    // Offered no width either, for the two whose words or symbol can be narrower than a target.
    @Test(
        "A button as wide as what it says gets at least 44 points of width, whatever the text size",
        arguments: [Control.icon, .destructiveText],
        [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func aNarrowButtonGetsAtLeast44PointsOfWidth(control: Control, textSize: DynamicTypeSize) {
        let sut = UIHostingController(rootView: control.view.dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: .zero)

        #expect(actual.width >= 44)
    }

    /// A view that takes the touches a control over it lets through.
    struct Backdrop: UIViewRepresentable {
        let view: UIView
        func makeUIView(context: Context) -> UIView { view }
        func updateUIView(_ view: UIView, context: Context) {}
    }

    // A chip's capsule is shorter than its target, which only a touch finds: down the middle of the chip,
    // a touch every quarter point goes to it or to the view behind it.
    @Test(
        "A chip answers a touch over at least 44 points of height, whatever the text size",
        arguments: [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func aChipAnswersATouchOverAtLeast44Points(textSize: DynamicTypeSize) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let backdrop = UIView()
        let sut = ZStack {
            Backdrop(view: backdrop).ignoresSafeArea()
            Button("Headache") {}.buttonStyle(.chip(isSelected: false))
        }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 320, height: 400)
        window.rootViewController = UIHostingController(rootView: sut.dynamicTypeSize(textSize))
        window.isHidden = false
        window.layoutIfNeeded()

        let answered = stride(from: 0.0, to: 400, by: 0.25).filter { height in
            window.hitTest(CGPoint(x: 160, y: height), with: nil) !== backdrop
        }
        let actual = Double(answered.count) / 4

        // The backdrop takes the touches above and below the chip, so those counted are the chip's alone.
        #expect(try #require(answered.first) > 0)
        #expect(try #require(answered.last) < 399)
        #expect(actual >= 44)
    }

    @Test(
        "A row of chips makes room for their targets, whatever the text size",
        arguments: [DynamicTypeSize.xSmall, .small, .medium, .large, .xxxLarge]
    )
    func aRowOfChipsMakesRoomForTheirTargets(textSize: DynamicTypeSize) {
        let sut = UIHostingController(
            rootView: ChipRow { Button("Headache") {}.buttonStyle(.chip(isSelected: false)) }.dynamicTypeSize(textSize)
        )

        let actual = sut.sizeThatFits(in: CGSize(width: 335, height: 0))

        #expect(actual.height >= 44)
    }
}
