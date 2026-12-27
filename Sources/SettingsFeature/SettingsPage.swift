/// A page the settings list pushes: one for each row, in the order the list shows them.
enum SettingsPage: Hashable, CaseIterable {
    /// The pressure and temperature units.
    case units
    /// The kind of pain the one-tap buttons log.
    case mainKind
    /// What the predictions may read beyond the weather: the calendar, Health and the medications.
    case dataAndPermissions
    /// The forecast notification.
    case notifications
    /// Sync with the person's other devices.
    case sync
    /// Usage analytics.
    case analytics
    /// The features the person can try before they are for everyone.
    case newFeatures
    /// The onboarding again, the studies it cites, and the credit for the weather and air data.
    case about

    /// The page's title, which its row says too.
    var title: String {
        switch self {
        case .units: "Units"
        case .mainKind: "Your main kind of pain"
        case .dataAndPermissions: "Data and permissions"
        case .notifications: "Notifications"
        case .sync: "Sync"
        case .analytics: "Help improve Headfront"
        case .newFeatures: "Try new features"
        case .about: "About and sources"
        }
    }

    /// What VoiceOver says the row does.
    var hint: String {
        switch self {
        case .units: "Shows the units pressure and temperature show in."
        case .mainKind: "Shows the kind of pain the large button logs."
        case .dataAndPermissions: "Shows what Headfront may read beyond the weather."
        case .notifications: "Shows the forecast notification."
        case .sync: "Shows syncing with your other devices."
        case .analytics: "Shows whether you share how you use Headfront."
        case .newFeatures: "Shows features you can try early."
        case .about: "Shows the introduction, its sources and the data's sources."
        }
    }

    /// The identifier tests and the smoke test find the row by.
    var identifier: String {
        switch self {
        case .units: "settingsUnits"
        case .mainKind: "settingsMainKind"
        case .dataAndPermissions: "settingsData"
        case .notifications: "settingsNotifications"
        case .sync: "settingsSync"
        case .analytics: "settingsAnalytics"
        case .newFeatures: "settingsNewFeatures"
        case .about: "settingsAbout"
        }
    }
}
