import BazelSnapshotTesting
import SnapshotTesting
import SwiftUI
import Testing
import UIKit

// What every suite of snapshots relies on: that a picture doesn't depend on how far SwiftUI and UIKit had got when it
// was asked for.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct AssertBazelSnapshotTests {
    // Both cases are held to one reference, so the test's name and no argument names it.
    @Test("A page pushed just before its snapshot is drawn where one already on the screen is", arguments: [true, false])
    func pushedPage(isLaidOutBefore: Bool) throws {
        let navigation = Navigation()
        let controller = UIHostingController(
            rootView: PushingView(navigation: navigation)
                .environment(\.dynamicTypeSize, .xSmall)
                .environment(\.colorScheme, .light)
                .transaction { $0.disablesAnimations = true }
        )
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = .extraSmall
        window.traitOverrides.userInterfaceStyle = .light
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }

        navigation.showsPage = true
        if isLaidOutBefore { window.layoutIfNeeded() }

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: 844), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.preferredContentSizeCategory = .extraSmall
                    traits.userInterfaceStyle = .light
                }
            ),
            named: "page",
            testName: "pushedPage"
        )
    }

    @Test("A window with another text size than its picture is reported")
    func otherTraits() throws {
        let controller = UIHostingController(rootView: Text("Page"))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = .large
        window.traitOverrides.userInterfaceStyle = .light
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        withKnownIssue {
            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: .zero, size: CGSize(width: 390, height: 844), traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = .extraSmall
                        traits.userInterfaceStyle = .light
                    }
                ),
                named: "text"
            )
        } matching: { issue in
            "\(issue)".contains("traitOverrides")
        }
    }
}

@Observable
private final class Navigation {
    var showsPage = false
}

private struct PushingView: View {
    @Bindable var navigation: Navigation

    var body: some View {
        NavigationStack {
            Text("List")
                .navigationDestination(isPresented: $navigation.showsPage) {
                    ScrollView {
                        Text("Page")
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .toolbar(.visible, for: .navigationBar)
                }
        }
    }
}
