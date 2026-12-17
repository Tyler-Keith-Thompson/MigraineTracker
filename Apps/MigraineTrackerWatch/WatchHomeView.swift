import SwiftUI

// It lives in the app rather than a feature module because scripts/modules.py builds feature
// modules for iOS alone (IOS_MODULES); move it into a module once the watch has more than one screen.

/// The watch's one screen: the app's name over the pressure, which shows as a placeholder until the
/// watch reads one.
struct WatchHomeView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("Headfront")
                .font(.watchTitle)
                .foregroundStyle(.secondary)
            Text("--")
                .font(.watchFigure)
                .foregroundStyle(.primary)
                .accessibilityValue("Pressure not read yet")
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.5)
        // watchOS draws every app dark; this keeps previews and any future light context the same.
        .preferredColorScheme(.dark)
    }
}

// DesignSystem's type, copied: that module imports UIKit and is in IOS_MODULES, so it builds for
// iOS alone. Two lines duplicated cost less than a watch build of it for now.
extension Font {
    /// The app's name, as DesignSystem's `title2Bold`: scaled with Dynamic Type from the title 2 style.
    fileprivate static let watchTitle = Font.system(.title2, design: .rounded, weight: .bold)
    /// The pressure, as DesignSystem's `largeTitleBold`: scaled with Dynamic Type from the large
    /// title style, the largest that fits a watch's screen.
    fileprivate static let watchFigure = Font.system(.largeTitle, design: .rounded, weight: .bold)
}
