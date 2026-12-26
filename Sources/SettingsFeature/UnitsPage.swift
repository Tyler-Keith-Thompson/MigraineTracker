import Announcements
import DesignSystem
import PressureUnits
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

/// The Units page: the unit every pressure in the app shows in and the unit every temperature shows
/// in, each under its heading as two large choices, two to a row, one at the accessibility sizes.
///
/// Tapping the other choice picks it, keeps it for later launches and tracks the pick through the
/// environment's tracker; a line under the choices says it is in use, and VoiceOver says it too.
struct UnitsPage: View {
    /// The pressure unit picked, the settings' own.
    @Binding var unit: PressureUnit
    /// The temperature unit picked, the settings' own.
    @Binding var temperatureUnit: TemperatureUnit
    /// The pick made last, the settings' own.
    @Binding var lastPick: SettingsPick?
    // The settings' own, resolved in their container: SwiftUI builds this page from their `body`,
    // outside any container.
    /// The preference the pressure unit is kept in.
    let unitPreference: PressureUnitPreference
    /// The preference the temperature unit is kept in.
    let temperaturePreference: TemperatureUnitPreference
    /// Has VoiceOver say that a pick is in use.
    let announcements: AnnouncementService
    @ScaledSpacing(.betweenGroups) private var sectionSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.tracker) private var tracker

    var body: some View {
        SettingsPageLayout(title: SettingsPage.units.title) {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                unitSection(
                    "Pressure unit",
                    PressureUnit.allCases,
                    selected: unit,
                    inUse: lastPick == .pressureUnit ? unit.inUseWords : nil
                ) { option in
                    unit = option
                    unitPreference.setUnit(option)
                    lastPick = .pressureUnit
                    announcements.announce(option.inUseWords)
                    tracker.track(PressureUnitPicked(unit: PressureUnitPicked.Unit(option)))
                }
                // Beside the pressure's, as the history screen shows both.
                unitSection(
                    "Temperature unit",
                    TemperatureUnit.allCases,
                    selected: temperatureUnit,
                    inUse: lastPick == .temperatureUnit ? temperatureUnit.inUseWords : nil
                ) { option in
                    temperatureUnit = option
                    temperaturePreference.setUnit(option)
                    lastPick = .temperatureUnit
                    announcements.announce(option.inUseWords)
                    tracker.track(TemperatureUnitPicked(unit: TemperatureUnitPicked.Unit(option)))
                }
            }
        }
    }

    /// A unit's section: its heading, a choice for each unit, then, once one is picked, that it is in
    /// use.
    private func unitSection<Option: NamedUnit>(
        _ heading: String,
        _ options: [Option],
        selected: Option,
        inUse: String?,
        pick: @escaping (Option) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading(heading)
            ChoiceRows(options, columns: dynamicTypeSize.settingsChoiceColumns, spacing: rowSpacing) { option in
                SettingsChoice(title: "\(option.name) (\(option.symbol))", label: option.name, isSelected: option == selected) {
                    pick(option)
                }
            }
            if let inUse {
                SavedNote(inUse)
                    .accessibilityIdentifier("settingsPickInUse")
            }
        }
    }
}
