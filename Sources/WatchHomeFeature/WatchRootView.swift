import SwiftUI

// The shade goes round the screen rather than in it: hosted in a test, a screen holding one often never
// came back once a sheet opened as another closed.
/// The watch app's first view: its one screen, with what scrolls under the clock hidden.
public struct WatchRootView: View {
    public init() {}

    public var body: some View {
        WatchHomeView()
            .overlay(alignment: .top) { ClockShade() }
    }
}
