import SwiftUI

/// A one-point line in `Color.hairline` across the width it is given, parting two parts of a screen;
/// it only decorates, so VoiceOver passes over it.
public struct Hairline: View {
    /// The line.
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(Color.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}
