import Foundation
import MigraineLog
import TrainingSetModule

// The logging's start isn't kept with the model: it moves only when an entry is backdated before
// the earliest one, and the model is fitted again within the hour anyway. So is a change to another
// kind's entry or to a trigger, which moves the examples of past hours only.
/// One kind's entries, and everything logged as a model of the kind reads it.
struct KindLog {
    /// The kind's entries.
    let entries: [MigraineEntry]
    /// The kind.
    private let kind: PainKind.Category
    /// Every kind's entries, as the kind's model reads them.
    let painLog: PainLog

    /// The start of the person's earliest entry of any kind: no hour before it counts as one without
    /// an entry.
    var loggingStart: Date {
        painLog.loggingStart
    }

    // The headaches other apps keep in Apple Health are left out, though the app may read them. An
    // attack the person logs here is often logged in another app too, or copied there by one, at
    // another time or as another severity, and nothing in Health says two samples are one attack. So
    // each would tell the model that a headache comes with the person's own migraine, which is the
    // same pain counted twice. Rejected: dropping those close to an entry here, as a headache that
    // comes some hours before a migraine is just what the model is to learn from.
    /// The log of `kind` among `log`, every entry of any kind.
    ///
    /// - Parameters:
    ///   - kind: The kind the model is for.
    ///   - log: Every entry logged, of any kind.
    ///   - loggingStart: When the person began logging any kind.
    init(_ kind: PainKind.Category, in log: [MigraineEntry], loggingStart: Date) {
        self.kind = kind
        entries = log.filter { $0.kind.category == kind }
        painLog = PainLog(
            entries: log.map { PainLog.Entry($0, isOwnKind: $0.kind.category == kind) },
            ownKind: PainLog.Kind(kind.kind),
            loggingStart: loggingStart
        )
    }

    // Apart from painLog, as only a fit weighs its hours by the answers, and reading them opens the
    // models' whole file.
    /// ``painLog`` with the answers to the app's questions, as a fit of the kind's model reads it.
    ///
    /// - Parameter negativeAnswers: The hours the person said they had no pain of each kind at.
    func painLog(negativeAnswers: [PainKind.Category: [Date]]) -> PainLog {
        PainLog(
            entries: painLog.entries,
            ownKind: painLog.ownKind,
            loggingStart: painLog.loggingStart,
            ownKindDenials: negativeAnswers[kind] ?? [],
            answers: negativeAnswers.values.flatMap(\.self)
        )
    }
}

extension PainLog.Entry {
    // An entry kept before entries carried the time of their last change has none, and counts from its
    // start. One backdated then is known too early, so at the hours between its start and when it was
    // logged the model takes it for something the person had already said. Accepted: nothing in the
    // record tells such an entry from one logged as it began, which most are, and leaving them all out
    // would throw away the log a person has kept so far.
    /// `entry` as a model reads it, of the model's own kind or not.
    fileprivate init(_ entry: MigraineEntry, isOwnKind: Bool) {
        self.init(
            start: entry.start,
            knownFrom: entry.changedAt,
            kind: PainLog.Kind(entry.kind),
            isOwnKind: isOwnKind,
            triggers: Set(entry.triggers.common.map(PainLog.Trigger.init)).union(entry.triggers.other == nil ? [] : [.other])
        )
    }
}

extension PainLog.Kind {
    /// The kind `kind` counts as: joint pain anywhere is one, and every kind the person named another.
    fileprivate init(_ kind: PainKind) {
        self = switch kind {
        case .migraine: .migraine
        case .headache: .headache
        case .jointPain: .jointPain
        case .backPain: .backPain
        case .other: .other
        }
    }
}

extension PainLog.Trigger {
    /// The trigger `trigger` is.
    fileprivate init(_ trigger: Trigger) {
        self = switch trigger {
        case .poorSleep: .poorSleep
        case .stress: .stress
        case .alcohol: .alcohol
        case .caffeine: .caffeine
        case .skippedMeal: .skippedMeal
        case .period: .period
        case .brightLight: .brightLight
        case .strongSmell: .strongSmell
        }
    }
}
