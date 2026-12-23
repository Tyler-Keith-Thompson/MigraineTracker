import CalendarService
import DependencyInjection
import HealthService

// The switches rather than the data they let in, as the access is in RiskInputs: what the calendar
// and Health hold changes on its own and is read again when the hour moves, while a switch flipped
// is a change the person expects to see at once. Kept with each model too, so a model fitted with
// the person's Health data isn't used once they turned it off, nor one fitted without it once they
// turned it back on.
/// Which of the person's own data the app may use for its predictions: their calendar
/// (``/CalendarService/CalendarUsePreference``), their Health data
/// (``/HealthService/HealthUsePreference``) and their medications
/// (``/HealthService/MedicationUsePreference``).
struct DataUse: Hashable, Sendable, Codable {
    /// Whether the app may use the calendar.
    let calendar: Bool
    /// Whether the app may use the Health data.
    let health: Bool
    /// Whether the app may use the medications.
    let medications: Bool

    /// Every switch on, as each is until the person turns it off, and as a model kept before the
    /// switches existed was fitted.
    static let allOn = DataUse(calendar: true, health: true, medications: true)
}

// A type of its own so the service holds the three switches as one: each is resolved with the
// service, in the container that resolves it, as the service's own dependencies are.
/// The three switches as the risk service reads them.
struct DataUseSwitches: Sendable {
    @ConstructorInjected(Container.calendarUsePreference) private var calendar: CalendarUsePreference
    @ConstructorInjected(Container.healthUsePreference) private var health: HealthUsePreference
    @ConstructorInjected(Container.medicationUsePreference) private var medications: MedicationUsePreference

    /// Which of their data the person lets the app use now.
    var now: DataUse {
        DataUse(calendar: calendar.isOn, health: health.isOn, medications: medications.isOn)
    }
}
