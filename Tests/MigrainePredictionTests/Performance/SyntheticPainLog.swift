import Foundation
import Generators
import Sampling
import TrainingSetModule

/// A ``SyntheticPerson``'s pain log: headaches that come at random, and migraines that follow what the
/// ``Cause`` says.
///
/// A seed gives the same log on every platform.
struct SyntheticPainLog {
    /// What the migraines follow.
    enum Cause: CaseIterable {
        /// A fall in the pressure over the day around them.
        case fallingPressure
        /// A headache, 2 to 10 hours before, six times in ten.
        case headache
        /// Nothing.
        case chance
    }

    /// How long after the first weather the person begins logging, in hours.
    private static let hoursBeforeLogging = 240

    /// When each migraine started, earliest first.
    let migraines: [Date]
    /// The log as a model of the migraines reads it.
    let painLog: PainLog
    /// The person who kept it.
    private let person: SyntheticPerson

    /// The log `person` keeps over all of their weather.
    init(_ person: SyntheticPerson, cause: Cause) {
        self.person = person
        // A stream of its own, so the same person has the same weather whatever the migraines follow.
        var pain = Xoshiro256StarStar(seed: person.seed &+ 1_000_000)
        let fronts = person.fronts
        var headacheHours: [Double] = []
        var migraineHours: [Double] = []
        for hour in Self.hoursBeforeLogging ..< fronts.count {
            if pain.bernoulli(1.0 / 144) {
                headacheHours.append(Double(hour) + pain.uniform(in: 0 ..< 1))
                if cause == .headache, pain.bernoulli(0.6) {
                    migraineHours.append(headacheHours[headacheHours.count - 1] + pain.uniform(in: 2 ..< 10))
                }
            }
            let fall = hour + 6 < fronts.count ? fronts[hour - 18] - fronts[hour + 6] : 0
            let chance = switch cause {
            case .fallingPressure: fall > 8 ? 1.0 / 36 : 1.0 / 480
            case .headache: 1.0 / 960
            case .chance: 1.0 / 192
            }
            if pain.bernoulli(chance) {
                migraineHours.append(Double(hour) + pain.uniform(in: 0 ..< 1))
            }
        }
        // One attack at a time: a migraine within 30 hours of the one before it is left out.
        migraines = migraineHours.sorted().reduce(into: []) { kept, hour in
            if hour - (kept.last ?? -.infinity) > 30 {
                kept.append(hour)
            }
        }.map { SyntheticPerson.start.addingTimeInterval($0 * 3_600) }
        painLog = PainLog(
            entries: headacheHours
                .map { PainLog.Entry(start: SyntheticPerson.start.addingTimeInterval($0 * 3_600), kind: .headache, isOwnKind: false) }
                + migraines.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
            ownKind: .migraine,
            loggingStart: SyntheticPerson.start.addingTimeInterval(Double(Self.hoursBeforeLogging) * 3_600)
        )
    }

    // The person's hours, read and labelled here with the log as TrainingSet reads and labels them, so
    // the three causes and every count share one training set: the weather's features take far longer
    // to work out than the log's.
    /// Each hour of the person's from the logging's start up to `end`, with the log's features, whether
    /// a migraine followed within a day, and the log's weight.
    func examples(to end: Date) -> [TrainingExample] {
        person.hours.filter { $0.hour >= painLog.loggingStart && $0.hour < end }.map { example in
            let label = migraines.contains { $0 > example.hour && $0.timeIntervalSince(example.hour) <= 24 * 3_600 }
            return TrainingExample(
                hour: example.hour,
                features: example.features.reading(painLog, now: example.hour),
                label: label,
                weight: painLog.weight(at: example.hour, label: label)
            )
        }
    }
}
