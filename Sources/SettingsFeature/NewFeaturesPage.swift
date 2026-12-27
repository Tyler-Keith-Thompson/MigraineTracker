import DesignSystem
import OptionalFeatures
import SwiftUI

/// The Try new features page: what these features are, then each one's sentence, a switch under its
/// name, off until the person turns it on, and where it stands.
///
/// A flip takes effect the next time the screen that holds the feature shows. It is kept on this
/// device and told to nobody, usage analytics included.
struct NewFeaturesPage: View {
    /// The features turned on, the settings' own.
    @Binding var turnedOn: Set<OptionalFeature>
    // The settings' own, resolved in their container: SwiftUI builds this page from their `body`,
    // outside any container.
    /// The preference each switch turns its feature on and off in.
    let preference: OptionalFeaturePreference
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        SettingsPageLayout(title: SettingsPage.newFeatures.title) {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text("Features we're still working on. Turn one on to try it. They may change or go away.")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadingReadableWidth()
                ForEach(OptionalFeature.allCases, id: \.self) { feature in
                    section(feature)
                }
            }
        }
    }

    private func section(_ feature: OptionalFeature) -> some View {
        let isOn = turnedOn.contains(feature)
        return VStack(alignment: .leading, spacing: rowSpacing) {
            SwitchRow(title: feature.title, isOn: isOn, identifier: "\(feature.rawValue)Switch") {
                if isOn {
                    preference.turnOff(feature)
                    turnedOn.remove(feature)
                } else {
                    preference.turnOn(feature)
                    turnedOn.insert(feature)
                }
            }
            Text(feature.summary)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
            InlineNote(feature.standing(isOn: isOn))
                .leadingReadableWidth()
                .accessibilityIdentifier("\(feature.rawValue)Status")
        }
    }
}
