import Foundation
import MigraineLog
import MigrainePrediction
import PressureUnits

// Which pick rather than its words: the page writes them from the value it holds, so they can't say
// one thing while the choice marked says another.
/// The pick the person made last on the page showing, which its section says is in use until the next
/// one or until the person goes back to the list.
enum SettingsPick: Hashable {
    /// The unit every pressure shows in.
    case pressureUnit
    /// The unit every temperature shows in.
    case temperatureUnit
    /// The kind of pain the one-tap buttons log.
    case mainKind
    /// The hours no question goes out in.
    case quietHours
}

// Each value's words name what follows it across the app, as VoiceOver reads them too: a unit by its
// name rather than its symbol, which VoiceOver spells out.
extension PressureUnit {
    /// That every pressure shows in it: "Every pressure now shows in inches of mercury."
    var inUseWords: String {
        switch self {
        case .inchesOfMercury: "Every pressure now shows in inches of mercury."
        case .hectopascals: "Every pressure now shows in hectopascals."
        }
    }
}

extension TemperatureUnit {
    /// That every temperature shows in it: "Every temperature now shows in degrees Fahrenheit."
    var inUseWords: String {
        "Every temperature now shows in degrees \(name)."
    }
}

extension PainKind {
    /// That one tap logs it: "Home and your watch now log joint pain with one tap."
    var inUseWords: String {
        "Home and your watch now log \(withArticle) with one tap."
    }
}

extension QuietHours {
    /// That the hours picked hold: "Quiet hours now run from 11 PM until 8 AM.", or "Quiet hours are now
    /// off." when they start and end at the same hour.
    ///
    /// - Parameter locale: The locale whose clock, 12- or 24-hour, the hours are written in.
    func inUseWords(locale: Locale) -> String {
        guard !isEmpty else { return "Quiet hours are now off." }
        return "Quiet hours now run from \(Self.clockWords(minute: start, locale: locale)) until \(Self.clockWords(minute: end, locale: locale))."
    }
}
