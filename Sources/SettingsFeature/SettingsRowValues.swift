import MigraineLog
import OptionalFeatures
import PressureUnits
import UsageAnalytics

// A value apart from SettingsView, which holds the state it is made from, so the screen's file stays
// within its length limit and what each row says reads in one place.
/// What each row of the settings list shows of its page's setting now: "inHg · °F", "Migraine",
/// "Health on", "On".
struct SettingsRowValues {
    /// The unit every pressure shows in.
    let unit: PressureUnit
    /// The unit every temperature shows in.
    let temperatureUnit: TemperatureUnit
    /// The kind of pain the one-tap buttons log.
    let mainKind: PainKind
    /// The data the predictions read beyond the weather: granted and switched on.
    let dataInUse: Set<DataUseSwitched.Source>
    /// Whether the forecast notification is on.
    let notificationsOn: Bool
    /// Where syncing stands.
    let sync: SyncStep
    /// Whether usage analytics is on.
    let analyticsGranted: Bool
    /// The optional features turned on.
    let featuresOn: Set<OptionalFeature>

    /// What `page`'s row shows of its setting now, or nil for a page that holds none.
    func value(of page: SettingsPage) -> String? {
        switch page {
        case .units: "\(unit.symbol) · \(temperatureUnit.symbol)"
        case .mainKind: mainKind.title
        // By name, as the page's sections say it: "Health on", "Calendar and Health on", "Off".
        case .dataAndPermissions: dataInUse.listValue
        case .notifications: notificationsOn ? "On" : "Off"
        case .sync: sync.value
        case .analytics: analyticsGranted ? "On" : "Off"
        case .newFeatures: featuresOn.isEmpty ? "Off" : "\(featuresOn.count) on"
        case .about: nil
        }
    }

    /// What VoiceOver says of `page`'s setting: the units by name, as it would spell a symbol out.
    func spokenValue(of page: SettingsPage) -> String? {
        page == .units ? "\(unit.name), \(temperatureUnit.name)" : value(of: page)
    }
}
