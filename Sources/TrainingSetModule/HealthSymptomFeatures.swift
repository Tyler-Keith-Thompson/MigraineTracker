import Foundation
import HealthService

extension TrainingExample {
    // Thirty-three symptoms in six groups rather than a feature each: most are noted rarely, a few
    // times a year if at all, so a weight each would fit a handful of chance hours, and every weight
    // widens the model each hour is fitted with. The groups follow what the symptoms say of the body
    // before an attack: an infection of the airways (fever and chills with it, and the loss of smell
    // and taste a cold brings), the gut (nausea and vomiting are close kin of the migraine's own
    // symptoms), the heart, pain elsewhere, the hormonal cycle (hot flashes, night sweats, breast and
    // pelvic pain, acne, and the menopause's dryness, hair loss and incontinence), and the rest
    // (changes in sleep, memory lapses). The five symptoms the model already weighs alone (nausea,
    // dizziness, fatigue, appetite and mood changes) stay apart, as prodrome symptoms the
    // literature names. Rejected: a feature a symptom (thirty-three rarely set columns), one count
    // of every symptom (a cold and chest pain would weigh the same), other apps' headaches (one
    // logged in the day before may be the very attack the hour's label marks).
    /// The symptoms the person noted in the 24 hours up to an hour, counted in groups.
    ///
    /// Each counts the records that started in the 24 hours up to the hour, and is `nil` when there
    /// are none, as the five symptoms ``HealthFeatures`` counts alone are.
    public struct HealthSymptomFeatures: Hashable, Sendable {
        /// The airways and infection: a runny nose, sinus congestion, a sore throat, coughing,
        /// wheezing, shortness of breath, a loss of smell or of taste, a fever and chills.
        public let respiratory: Int?
        /// The gut: abdominal cramps, bloating, constipation, diarrhea, vomiting and heartburn.
        public let digestive: Int?
        /// The heart: a skipped heartbeat, a rapid, pounding or fluttering one, chest tightness or
        /// pain, and fainting.
        public let cardiac: Int?
        /// Pain elsewhere: lower back pain and a generalized body ache.
        public let pain: Int?
        /// The hormonal cycle: hot flashes, night sweats, breast pain, pelvic pain, acne, vaginal
        /// dryness, hair loss, dry skin and bladder incontinence.
        public let hormonal: Int?
        /// The rest: changes in sleep and memory lapses.
        public let other: Int?
        // Read from the days before the 24 hours the counts read, as the flow's tracking is, so that
        // whether a count of none means none never turns on the symptoms it counts.
        /// Whether the person keeps track of their symptoms: whether they noted any symptom, the five
        /// ``HealthFeatures`` counts alone among them, in the 60 days before the 24 hours up to the
        /// hour. A count's `nil` reads as none only then.
        public let keepsTrack: Bool

        /// The symptoms' features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - respiratory: The airways' and infection's symptoms.
        ///   - digestive: The gut's symptoms.
        ///   - cardiac: The heart's symptoms.
        ///   - pain: Pain elsewhere.
        ///   - hormonal: The hormonal cycle's symptoms.
        ///   - other: The rest.
        ///   - keepsTrack: Whether the person noted a symptom in the 60 days before the day before.
        public init(
            respiratory: Int? = nil,
            digestive: Int? = nil,
            cardiac: Int? = nil,
            pain: Int? = nil,
            hormonal: Int? = nil,
            other: Int? = nil,
            keepsTrack: Bool = false
        ) {
            self.respiratory = respiratory
            self.digestive = digestive
            self.cardiac = cardiac
            self.pain = pain
            self.hormonal = hormonal
            self.other = other
            self.keepsTrack = keepsTrack
        }

        /// The features `levels` gives at `time`.
        init(levels: HealthLevels, at time: TimeInterval) {
            func count(_ types: [HealthDataType]) -> Int? {
                let count = types.reduce(0) { count, type in
                    count + levels[type].window(after: time - Self.day, through: time).count
                }
                return count == 0 ? nil : count
            }
            self.init(
                respiratory: count(Self.respiratoryKinds),
                digestive: count(Self.digestiveKinds),
                cardiac: count(Self.cardiacKinds),
                pain: count(Self.painKinds),
                hormonal: count(Self.hormonalKinds),
                other: count(Self.otherKinds),
                keepsTrack: Self.trackedKinds.contains { type in
                    !levels[type].window(after: time - Self.day - Self.trackingSpan, through: time - Self.day).isEmpty
                }
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60
        /// How far before the day before the hour a symptom noted says the person keeps track: 60
        /// days.
        private static let trackingSpan: TimeInterval = 60 * day
        /// Every symptom the person notes: the five ``HealthFeatures`` counts alone and those of the
        /// groups.
        private static let trackedKinds = [HealthDataType.nausea, .dizziness, .fatigue, .appetiteChanges, .moodChanges]
            + respiratoryKinds + digestiveKinds + cardiacKinds + painKinds + hormonalKinds + otherKinds
        /// The symptoms ``respiratory`` counts.
        static let respiratoryKinds: [HealthDataType] = [
            .runnyNose, .sinusCongestion, .soreThroat, .coughing, .wheezing, .shortnessOfBreath, .lossOfSmell, .lossOfTaste, .fever,
            .chills
        ]
        /// The symptoms ``digestive`` counts.
        static let digestiveKinds: [HealthDataType] = [.abdominalCramps, .bloating, .constipation, .diarrhea, .vomiting, .heartburn]
        /// The symptoms ``cardiac`` counts.
        static let cardiacKinds: [HealthDataType] = [.skippedHeartbeat, .rapidPoundingOrFlutteringHeartbeat, .chestTightnessOrPain, .fainting]
        /// The symptoms ``pain`` counts.
        static let painKinds: [HealthDataType] = [.lowerBackPain, .generalizedBodyAche]
        /// The symptoms ``hormonal`` counts.
        static let hormonalKinds: [HealthDataType] = [
            .hotFlashes, .nightSweats, .breastPain, .pelvicPain, .acne, .vaginalDryness, .hairLoss, .drySkin, .bladderIncontinence
        ]
        /// The symptoms ``other`` counts.
        static let otherKinds: [HealthDataType] = [.sleepChanges, .memoryLapse]
    }
}
