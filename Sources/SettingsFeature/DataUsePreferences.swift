import CalendarService
import HealthService
import UsageAnalytics

/// The app's own switches for the data its predictions may read beyond the weather, a preference a
/// source, read and written by the source it is for.
struct DataUsePreferences {
    /// Whether the app reads the calendar.
    let calendar: CalendarUsePreference
    /// Whether the app reads the Health data.
    let health: HealthUsePreference
    /// Whether the app reads the medications.
    let medications: MedicationUsePreference

    /// The sources whose switch is on.
    var inUse: Set<DataUseSwitched.Source> {
        Set(DataUseSwitched.Source.allCases.filter { source in
            switch source {
            case .calendar: calendar.isOn
            case .health: health.isOn
            case .medications: medications.isOn
            }
        })
    }

    /// Turns `source`'s switch on or off, which its readers hear at once.
    func turn(_ source: DataUseSwitched.Source, on isOn: Bool) {
        switch (source, isOn) {
        case (.calendar, true): calendar.turnOn()
        case (.calendar, false): calendar.turnOff()
        case (.health, true): health.turnOn()
        case (.health, false): health.turnOff()
        case (.medications, true): medications.turnOn()
        case (.medications, false): medications.turnOff()
        }
    }
}

extension Set<DataUseSwitched.Source> {
    /// Puts `source` in the set when `isIncluded`, and takes it out otherwise.
    mutating func set(_ source: DataUseSwitched.Source, included isIncluded: Bool) {
        if isIncluded { insert(source) } else { remove(source) }
    }

    /// The settings list's value for these sources, in the page's order: "Off", "Health on",
    /// "Calendar and Health on", "Calendar, Health and Medications on".
    var listValue: String {
        let names = DataUseSwitched.Source.allCases.filter(contains).map(\.listName)
        return switch names.count {
        case 0: "Off"
        case 1: "\(names[0]) on"
        default: "\(names.dropLast().joined(separator: ", ")) and \(names[names.count - 1]) on"
        }
    }
}

extension DataUseSwitched.Source {
    /// The source's name in the settings list's value.
    fileprivate var listName: String {
        switch self {
        case .calendar: "Calendar"
        case .health: "Health"
        case .medications: "Medications"
        }
    }
}
