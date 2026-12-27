import Foundation

extension TrainingExample {
    /// What the person had logged before the hour: how much of each kind of pain and how lately, and
    /// what they noted came before it.
    ///
    /// Every feature is `nil` before the person began logging, and without a log. From then on a kind
    /// not logged is a value of its own: no entry, the latest a week ago or more.
    public struct LogFeatures: Hashable, Sendable {
        /// The attacks of the model's own kind, entries within a day of an attack's first counted as
        /// that attack (``PainLog/attackWindow``).
        public let own: PainKindFeatures?
        /// The entries of each other kind; none for the model's own kind, which ``own`` holds, but for
        /// ``PainLog/Kind/other``, which then holds the kinds the person named beside the model's.
        public let kinds: [PainLog.Kind: PainKindFeatures]
        /// How many entries of any kind that started in the 3 days up to the hour noted each trigger,
        /// or `nil` before the person began logging.
        public let triggers: [PainLog.Trigger: Int]?

        /// A week, the span the entries of a kind are read over, in hours.
        public static let weekInHours = 168.0
        /// The span the triggers are counted over, in hours.
        static let triggerSpanInHours = 72.0

        /// The features given; every one missing unless given.
        ///
        /// - Parameters:
        ///   - own: The attacks of the model's own kind.
        ///   - kinds: The entries of each other kind.
        ///   - triggers: How many entries of the 3 days up to the hour noted each trigger.
        public init(own: PainKindFeatures? = nil, kinds: [PainLog.Kind: PainKindFeatures] = [:], triggers: [PainLog.Trigger: Int]? = nil) {
            self.own = own
            self.kinds = kinds
            self.triggers = triggers
        }

        // The entries of the example's own past as the log had them then: an entry the person added
        // or changed later says nothing at an hour before, though its start is earlier, since a
        // prediction made at that hour didn't have it. Counted anyway, a headache added to the log
        // along with the migraine that followed it would look like a warning no one was given. The
        // price is that an old entry changed today, its triggers say, counts only from today on.
        // An entry from another device counts from when it was changed there (knownFrom), not from when
        // it arrived here, which nothing keeps.
        /// What the person had logged by `hour`, on any of their devices, of the entries of `log` that
        /// had started by then.
        init(_ log: PainLog, at hour: Date) {
            self.init(log.entries.filter { $0.knownFrom <= hour }, of: log, at: hour)
        }

        // Without a look at when the log came to hold each entry: it holds them all, whatever clock
        // the device that made the change went by.
        /// What `log` holds now, `now`, of the entries that have started.
        fileprivate init(_ log: PainLog, now: Date) {
            self.init(log.entries.filter { $0.start <= now }, of: log, at: now)
        }

        /// The features at `hour` of `entries`, those of `log` known then, in the order they started.
        private init(_ entries: [PainLog.Entry], of log: PainLog, at hour: Date) {
            guard hour >= log.loggingStart else {
                self.init()
                return
            }
            let others = PainLog.Kind.allCases.filter { $0 != log.ownKind || $0 == .other }
            let week = entries.filter { hour.timeIntervalSince($0.start) < Self.weekInHours * 60 * 60 }
            let recent = week.filter { hour.timeIntervalSince($0.start) < Self.triggerSpanInHours * 60 * 60 }
            // The attacks from every entry known, as where one begins hangs on those before it.
            self.init(
                own: PainKindFeatures(starts: PainLog.attackStarts(of: entries.filter(\.isOwnKind).map(\.start)), at: hour),
                kinds: Dictionary(uniqueKeysWithValues: others.map { kind in
                    (kind, PainKindFeatures(starts: week.filter { !$0.isOwnKind && $0.kind == kind }.map(\.start), at: hour))
                }),
                triggers: Dictionary(uniqueKeysWithValues: PainLog.Trigger.allCases.map { trigger in
                    (trigger, recent.count { $0.triggers.contains(trigger) })
                })
            )
        }
    }
}

extension TrainingExample.Features {
    /// These features with what `log` holds now, at `now` rather than at the features' whole hour, so
    /// an entry logged since that hour counts at once.
    ///
    /// - Parameters:
    ///   - log: The log, as a model of one kind reads it.
    ///   - now: The time the features are read for.
    /// - Returns: The same features, their log features those of `log` at `now`.
    public func reading(_ log: PainLog, now: Date) -> TrainingExample.Features {
        var features = self
        features.log = TrainingExample.LogFeatures(log, now: now)
        return features
    }
}
