import DebugDrawer
import SwiftUI

extension View {
    /// Opens and closes the debug drawer on Control-D (a hardware keyboard, or the simulator's) or a
    /// press and hold of two fingers for a second. Release builds leave the view as it is.
    func debugDrawerTrigger() -> some View {
        #if DEBUG
            background {
                Button("Debug drawer") { DebugDrawer.shared.toggle() }
                    .keyboardShortcut("d", modifiers: .control)
                    .accessibilityLabel("Debug drawer, open or close")
                    .hidden()
                TwoFingerHoldInstaller()
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        #else
            self
        #endif
    }
}

#if DEBUG
    // DebugDrawer binds no gesture of its own, and SwiftUI has no press of two fingers, so a view
    // with no size puts a UIKit recognizer on the window it lands in, once a window. On the window,
    // the press works over every screen and sheet; it recognizes beside every other gesture and
    // takes no touch from them, so a one-finger scrub of History's chart goes on as before.
    /// Puts a ``TwoFingerHold`` on the window it is shown in.
    private struct TwoFingerHoldInstaller: UIViewRepresentable {
        func makeUIView(context _: Context) -> TwoFingerHoldAnchor {
            TwoFingerHoldAnchor()
        }

        func updateUIView(_: TwoFingerHoldAnchor, context _: Context) {}
    }

    /// A view that adds a ``TwoFingerHold`` to each window it moves into that has none.
    private final class TwoFingerHoldAnchor: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, !(window.gestureRecognizers ?? []).contains(where: { $0 is TwoFingerHold }) else { return }
            window.addGestureRecognizer(TwoFingerHold())
        }
    }

    /// Two fingers held still for a second, which opens or closes the debug drawer.
    private final class TwoFingerHold: UILongPressGestureRecognizer, UIGestureRecognizerDelegate {
        init() {
            super.init(target: nil, action: nil)
            addTarget(self, action: #selector(toggleDrawer))
            numberOfTouchesRequired = 2
            minimumPressDuration = 1
            cancelsTouchesInView = false
            delaysTouchesEnded = false
            delegate = self
        }

        @objc private func toggleDrawer() {
            if state == .began {
                DebugDrawer.shared.toggle()
            }
        }

        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool {
            true
        }
    }
#endif
