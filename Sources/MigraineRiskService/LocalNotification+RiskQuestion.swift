import Foundation
import MigraineLog

extension LocalNotification {
    // The question never says risk, forecast or coming: being told a migraine is on its way can
    // bring one on (MT-99), so until the predictions have earned it the app only asks about now. Nor
    // what to do about it (charter N3). One identifier a kind, which the morning question shares, so
    // a later question replaces one still showing.
    /// The question whether `question`'s kind is here now, "Are you having a migraine?", or came
    /// around its time of the night, "Did you have a migraine around 2 AM?" or "… around 10:20 PM?",
    /// that time on `calendar`'s clock; with Yes and No.
    ///
    /// - Throws: `EncodingError` alone, which a question never causes.
    static func riskQuestion(_ question: RiskQuestion, calendar: Calendar) throws -> LocalNotification {
        let title = switch question.moment {
        case .now: question.kind.kind.questionNow
        case .overnight(let hour): question.kind.kind.questionAbout(timeWords(hour, calendar: calendar))
        }
        return LocalNotification(
            identifier: "riskQuestion:" + question.kind.notificationIdentifier,
            title: title,
            body: "Answer Yes or No. Each answer helps Headfront learn your pattern.",
            categoryIdentifier: RiskQuestionCategory.identifier,
            userInfo: try question.userInfo()
        )
    }

    // Only once the kind's day-ahead predictions are right 9 times in 10 (DayAheadPrecision), and
    // never further than the risk's day. It says what the risk is, never what to do about it
    // (charter N3). The identifier the high-risk notification had.
    /// The warning that the risk of `kind` is high for the next day: "High migraine risk" over "Your
    /// migraine risk is high for the next 24 hours."
    static func riskWarning(of kind: PainKind.Category) -> LocalNotification {
        LocalNotification(
            identifier: kind.notificationIdentifier,
            title: "High \(kind.kind.name) risk",
            body: "Your \(kind.kind.name) risk is high for the next 24 hours."
        )
    }

    // Built by hand rather than with a date format: the format styles put a narrow no-break space
    // before AM, and drop or keep the minutes by locale. The person's clock decides 12 or 24 hours.
    // The minutes only off the hour, which a night's peak is only when the quiet hours began off it.
    /// `time` as the person's clock names it: "2 AM" or "10:20 PM" on a 12-hour clock, "02:00" or
    /// "22:20" on a 24-hour one.
    static func timeWords(_ time: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let minutes = (minute < 10 ? ":0" : ":") + "\(minute)"
        let cycle = (calendar.locale ?? .autoupdatingCurrent).hourCycle
        guard cycle == .oneToTwelve || cycle == .zeroToEleven else {
            return (hour < 10 ? "0" : "") + "\(hour)" + minutes
        }
        let symbol = hour < 12 ? calendar.amSymbol : calendar.pmSymbol
        return "\(hour % 12 == 0 ? 12 : hour % 12)" + (minute == 0 ? "" : minutes) + " \(symbol)"
    }
}

extension PainKind {
    // "Flaring" for the kinds that last and come and go, as a person with joint pain says it; the
    // name as the person wrote it for another kind.
    /// The question whether this kind is here now: "Are you having a migraine?", "Is your joint pain
    /// flaring?".
    fileprivate var questionNow: String {
        switch self {
        case .migraine: "Are you having a migraine?"
        case .headache: "Are you having a headache?"
        case .jointPain, .backPain, .other: "Is your \(name) flaring?"
        }
    }

    /// The question whether this kind came around `hour`: "Did you have a migraine around 2 AM?",
    /// "Did your joint pain flare around 2 AM?".
    fileprivate func questionAbout(_ hour: String) -> String {
        switch self {
        case .migraine: "Did you have a migraine around \(hour)?"
        case .headache: "Did you have a headache around \(hour)?"
        case .jointPain, .backPain, .other: "Did your \(name) flare around \(hour)?"
        }
    }
}

extension PainKind.Category {
    /// What tells this kind's notification from the others'.
    var notificationIdentifier: String {
        switch kind {
        case .migraine: "highMigraineRisk"
        case .headache: "highHeadacheRisk"
        case .jointPain: "highJointPainRisk"
        case .backPain: "highBackPainRisk"
        // The name folded as the category compares it, so two spellings of one kind replace each
        // other's notification; the identifier only decides which notification a new one replaces.
        case .other(let name): "highRisk:" + name.folded
        }
    }
}
