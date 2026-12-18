import Foundation

// Here rather than in each screen, as PainKind's words are: Home and History both name a trigger.
// The app is written in English only.
extension Trigger {
    /// The trigger as a noun inside a sentence: "poor sleep", "bright light or screens".
    public var name: String {
        switch self {
        case .poorSleep: "poor sleep"
        case .stress: "stress"
        case .alcohol: "alcohol"
        case .caffeine: "caffeine"
        case .skippedMeal: "skipped meal"
        case .period: "period"
        case .brightLight: "bright light or screens"
        case .strongSmell: "strong smell"
        }
    }

    /// The trigger as a button that picks it reads: "Poor sleep", "Bright light or screens".
    public var title: String {
        name.prefix(1).uppercased() + name.dropFirst()
    }
}

extension Triggers {
    /// Each trigger as a noun inside a sentence, in the order the app lists them, then the person's
    /// own as they wrote it: ["poor sleep", "stress", "Perfume"]; none when they said nothing.
    public var names: [String] {
        Trigger.allCases.filter(common.contains).map(\.name) + [other?.description].compactMap { $0 }
    }
}
