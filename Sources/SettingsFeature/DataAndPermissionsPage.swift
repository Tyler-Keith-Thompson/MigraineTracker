import CalendarService
import DesignSystem
import HealthService
import SwiftUI

/// The Data and permissions page: what the predictions may read beyond the weather, the calendar,
/// the Health data and the medications, a section each.
struct DataAndPermissionsPage: View {
    /// Where the calendar's answer stands, the settings' own.
    @Binding var calendarStep: CalendarStep
    /// Where the Health data's answer stands, the settings' own.
    @Binding var healthStep: HealthStep
    /// Where the medications' answer stands, the settings' own.
    @Binding var medicationStep: MedicationStep
    // The settings' own, resolved in their container: SwiftUI builds this page from their `body`,
    // outside any container.
    /// The service that asks for the calendar.
    let calendarService: CalendarService
    /// The service that asks for the Health data and the medications.
    let healthService: HealthService
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    /// The app's own switch for the calendar.
    let calendarUse: DataUseSwitch
    /// The app's own switch for the Health data.
    let healthUse: DataUseSwitch
    /// The app's own switch for the medications.
    let medicationUse: DataUseSwitch
    @ScaledSpacing(.betweenSections) private var sectionSpacing

    var body: some View {
        SettingsPageLayout(title: SettingsPage.dataAndPermissions.title) {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                CalendarSection(step: $calendarStep, calendarService: calendarService, deviceName: deviceName, use: calendarUse)
                // Beside the calendar, as both are what the app may learn from beyond the weather.
                HealthSection(step: $healthStep, healthService: healthService, deviceName: deviceName, use: healthUse)
                // Under Health, as the doses come from it, through a sheet of their own.
                MedicationSection(step: $medicationStep, healthService: healthService, use: medicationUse)
            }
        }
    }
}
