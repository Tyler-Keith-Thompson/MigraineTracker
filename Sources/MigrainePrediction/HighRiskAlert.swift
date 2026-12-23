import Foundation

// A rolling day rather than a calendar one: two notifications minutes apart across midnight would be
// two in a day by the person's reckoning, and a rolling day needs no time zone.
// The match's alert, the quiet hours' peak and the day-ahead predictions in the same record rather
// than records of their own: the service keeps, remembers and fails closed on one record a kind, and
// another threaded beside it would need all three again. Each is optional or empty when missing, so
// a record kept before it reads with none.
// Early sign or better before asking: a risk too early to tell says nothing about this person yet,
// and a question at every guess would teach them to ignore it. Twelve hours after an entry: the
// person has told the app already, and asking again within the episode helps no one.
// Whether this spell of high risk was asked about, rather than only whether the risk just turned
// high: the rules (certainty, the quiet hours, the hours after an entry, once a day) put a question
// off, never cancel it, so a spell that turned high while one held it back is asked about at the
// first risk of the spell they all allow. Rejected: asking only at the turn, which left a spell that
// turned high at night, or too soon after an entry, never asked about at all.
/// When the person is asked about, or warned of, a kind's high risk (charter D5): once a spell of
/// high risk, at its first risk at which how sure it is reaches ``minimumCertainty``, no question or
/// warning went out in the 24 hours before, and no entry of the kind started in the 12 hours before;
/// outside the quiet hours alone, a peak inside them asked about once they end. And, for a person who
/// asked for it, when they are told the weather looks like their episodes' days: when it matches and the last risk worked out with the
/// match alert on didn't, and no such alert went out in the 24 hours before.
///
/// A value: each risk worked out gives the next one with ``recording(_:at:sent:)`` and, while the
/// person wants the match's alert, ``recordingMatch(_:at:sent:)``.
public struct HighRiskAlert: Hashable, Sendable, Codable {
    /// How long after a question or warning the next may go out: 24 hours.
    public static let minimumInterval: TimeInterval = 24 * 60 * 60
    /// How long after an entry of the kind starts no question goes out: 12 hours.
    public static let quietAfterEntry: TimeInterval = 12 * 60 * 60
    /// How sure a risk must be before the person is asked about it: an early sign.
    public static let minimumCertainty = RiskCertainty.earlySign

    /// The level of the last risk worked out, or `nil` before the first.
    public let lastLevel: RiskLevel?
    /// Whether a question or warning went out since the risk last turned high; `false` while it isn't
    /// high.
    public let sentThisSpell: Bool
    /// When the last question or warning went out, or `nil` before the first.
    public let lastSent: Date?
    /// Whether the last risk worked out while the person wanted the match's alert matched, or `nil`
    /// before the first.
    public let lastMatched: Bool?
    /// When the last alert of a match went out, or `nil` before the first.
    public let lastMatchSent: Date?
    /// The hour the risk stood highest in the last quiet hours, not asked about yet, or `nil`.
    public let quietPeak: QuietPeak?
    /// The day-ahead predictions made, which decide whether the kind warns ahead.
    public let predictions: DayAheadPredictions

    /// A record of the last level worked out, whether its spell of high risk was asked about and when
    /// the last question went out, of the last match and when its last alert went out, of the quiet
    /// hours' peak and of the predictions made; none of any unless given.
    ///
    /// - Parameters:
    ///   - lastLevel: The level of the last risk worked out.
    ///   - sentThisSpell: Whether a question or warning went out since the risk last turned high;
    ///     `nil` reads as whether `lastLevel` is high, as a record kept before spells were tracked
    ///     does, since such a record asked only as the risk turned high.
    ///   - lastSent: When the last question or warning went out.
    ///   - lastMatched: Whether the last risk worked out with the match's alert on matched.
    ///   - lastMatchSent: When the last alert of a match went out.
    ///   - quietPeak: The hour the risk stood highest in the last quiet hours, not asked about yet.
    ///   - predictions: The day-ahead predictions made.
    public init(
        lastLevel: RiskLevel? = nil,
        sentThisSpell: Bool? = nil,
        lastSent: Date? = nil,
        lastMatched: Bool? = nil,
        lastMatchSent: Date? = nil,
        quietPeak: QuietPeak? = nil,
        predictions: DayAheadPredictions = DayAheadPredictions()
    ) {
        self.lastLevel = lastLevel
        self.sentThisSpell = sentThisSpell ?? (lastLevel == .high)
        self.lastSent = lastSent
        self.lastMatched = lastMatched
        self.lastMatchSent = lastMatchSent
        self.quietPeak = quietPeak
        self.predictions = predictions
    }

    /// Whether a question or warning is due now that the risk is `level`, as sure as `certainty`, at
    /// `now`, outside the quiet hours.
    ///
    /// - Parameters:
    ///   - level: The risk just worked out.
    ///   - certainty: How sure it is.
    ///   - now: When it was worked out.
    ///   - lastEntryStart: When the latest entry of the kind started, or `nil` with none.
    /// - Returns: `true` when `level` is high, no question or warning went out since it turned high
    ///   (it turns high here when the last level wasn't), `certainty` is at least
    ///   ``minimumCertainty``, no question or warning went out in the ``minimumInterval`` before `now`,
    ///   and no entry started in the ``quietAfterEntry`` before it; one sent after `now`, as when the
    ///   clock was set back, counts as within it.
    public func isDue(for level: RiskLevel, certainty: RiskCertainty, at now: Date, lastEntryStart: Date?) -> Bool {
        guard level == .high, !isSpellSent, certainty >= Self.minimumCertainty else { return false }
        return isOpen(at: now, lastEntryStart: lastEntryStart)
    }

    /// The record after a risk of `level` was worked out at `now`, and a question or warning was sent
    /// then or not: its spell counted as asked about once one was sent while it is high, and no
    /// longer once it isn't.
    ///
    /// - Parameters:
    ///   - level: The risk just worked out.
    ///   - now: When it was worked out.
    ///   - sent: Whether a question or warning went out for it.
    public func recording(_ level: RiskLevel, at now: Date, sent: Bool) -> HighRiskAlert {
        with(lastLevel: level, sentThisSpell: level == .high && (isSpellSent || sent), lastSent: sent ? now : lastSent)
    }

    /// Whether the spell of high risk the last level is in was asked about: `false` when the last
    /// level isn't high, so a high risk now starts a spell.
    private var isSpellSent: Bool {
        lastLevel == .high && sentThisSpell
    }

    /// The record after the risk stood at `peak` during the quiet hours: the higher of it and the
    /// peak kept for the same quiet hours, or it alone when the one kept is of other quiet hours.
    ///
    /// - Parameter peak: The hour and probability of the risk worked out, and when its quiet hours
    ///   began.
    public func recordingQuietPeak(_ peak: QuietPeak) -> HighRiskAlert {
        guard let kept = quietPeak, kept.quietSince == peak.quietSince, kept.probability >= peak.probability else {
            return with(quietPeak: .some(peak))
        }
        return self
    }

    /// The hour to ask about once the quiet hours have ended at `now`: the peak kept, unless it is a
    /// day old, an entry of the kind started since those quiet hours began or in the
    /// ``quietAfterEntry`` before `now`, or a question or warning went out in the ``minimumInterval``
    /// before `now`.
    ///
    /// - Parameters:
    ///   - now: When the risk is worked out.
    ///   - lastEntryStart: When the latest entry of the kind started, or `nil` with none.
    ///   - quietHours: The person's quiet hours.
    ///   - calendar: The calendar and time zone the person's clock reads in.
    /// - Returns: The peak's hour, or `nil` when nothing is to be asked, as within the quiet hours.
    public func morningQuestion(at now: Date, lastEntryStart: Date?, quietHours: QuietHours, calendar: Calendar) -> Date? {
        guard let quietPeak, !quietHours.contains(now, in: calendar), now.timeIntervalSince(quietPeak.hour) < Self.minimumInterval else {
            return nil
        }
        if let lastEntryStart, lastEntryStart >= quietPeak.quietSince, lastEntryStart <= now {
            return nil
        }
        return isOpen(at: now, lastEntryStart: lastEntryStart) ? quietPeak.hour : nil
    }

    /// The record once the quiet hours' peak was dealt with at `now`, asked about or not: no peak
    /// kept, and the question counted when `sent`.
    ///
    /// - Parameters:
    ///   - now: When it was dealt with.
    ///   - sent: Whether the morning question went out.
    public func recordingMorningQuestion(at now: Date, sent: Bool) -> HighRiskAlert {
        with(lastSent: sent ? now : lastSent, quietPeak: .some(nil))
    }

    // Not while an episode is under way: an hour that stays high after one started would count as
    // a prediction no entry follows, as the person logs an episode once, and pull the precision down
    // for an episode the risk was right about.
    /// The record with a day-ahead prediction made at `hour`, unless an entry of the kind started in
    /// the ``DayAheadPredictions/window`` before `now`.
    ///
    /// - Parameters:
    ///   - hour: The whole hour the risk for the next 24 hours was high at, the forecast read.
    ///   - now: When that risk was worked out.
    ///   - lastEntryStart: When the latest entry of the kind started, or `nil` with none; one after
    ///     `now` holds nothing back.
    public func recordingPrediction(at hour: Date, madeAt now: Date, lastEntryStart: Date?) -> HighRiskAlert {
        if let lastEntryStart, lastEntryStart <= now, now.timeIntervalSince(lastEntryStart) < DayAheadPredictions.window {
            return self
        }
        return with(predictions: predictions.recording(hour))
    }

    /// Whether an alert of a match is due now that the weather `matched` at `now`.
    ///
    /// - Parameters:
    ///   - matched: Whether the weather around now matched an episode's.
    ///   - now: When it was worked out.
    /// - Returns: `true` when it matched, the last risk worked out with the match's alert on didn't
    ///   (or there was none), and no alert of a match went out in the ``minimumInterval`` before
    ///   `now`; one sent after `now` counts as within it.
    public func isMatchDue(_ matched: Bool, at now: Date) -> Bool {
        guard matched, lastMatched != true else { return false }
        return lastMatchSent.map { now.timeIntervalSince($0) >= Self.minimumInterval } ?? true
    }

    /// The record after the weather `matched` or not at `now`, and an alert of it was sent then or
    /// not.
    ///
    /// - Parameters:
    ///   - matched: Whether the weather around now matched an episode's.
    ///   - now: When it was worked out.
    ///   - sent: Whether an alert went out for it.
    public func recordingMatch(_ matched: Bool, at now: Date, sent: Bool) -> HighRiskAlert {
        with(lastMatched: matched, lastMatchSent: sent ? now : lastMatchSent)
    }

    /// Whether neither a question in the ``minimumInterval`` before `now` nor an entry started in the
    /// ``quietAfterEntry`` before it holds one back.
    private func isOpen(at now: Date, lastEntryStart: Date?) -> Bool {
        if let lastEntryStart, lastEntryStart <= now, now.timeIntervalSince(lastEntryStart) < Self.quietAfterEntry {
            return false
        }
        guard let lastSent else { return true }
        return now.timeIntervalSince(lastSent) >= Self.minimumInterval
    }

    /// The record with the fields given changed and the rest as they are.
    private func with(
        lastLevel: RiskLevel?? = nil,
        sentThisSpell: Bool? = nil,
        lastSent: Date?? = nil,
        lastMatched: Bool?? = nil,
        lastMatchSent: Date?? = nil,
        quietPeak: QuietPeak?? = nil,
        predictions: DayAheadPredictions? = nil
    ) -> HighRiskAlert {
        HighRiskAlert(
            lastLevel: lastLevel ?? self.lastLevel,
            sentThisSpell: sentThisSpell ?? self.sentThisSpell,
            lastSent: lastSent ?? self.lastSent,
            lastMatched: lastMatched ?? self.lastMatched,
            lastMatchSent: lastMatchSent ?? self.lastMatchSent,
            quietPeak: quietPeak ?? self.quietPeak,
            predictions: predictions ?? self.predictions
        )
    }

    private enum CodingKeys: String, CodingKey {
        case lastLevel
        case sentThisSpell
        case lastSent
        case lastMatched
        case lastMatchSent
        case quietPeak
        case predictions
    }

    // Written by hand so a record kept before the spell, the peak and the predictions reads with none
    // (the spell as asked about while the last level is high, as such a record asked only as the risk
    // turned high), and one with none writes as it did then.
    /// The record `decoder` holds; no peak and no predictions when it holds none, and its spell asked
    /// about when it doesn't say and its last level is high.
    ///
    /// - Throws: What `decoder` throws for a field it holds that isn't one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lastLevel = try container.decodeIfPresent(RiskLevel.self, forKey: .lastLevel)
        sentThisSpell = try container.decodeIfPresent(Bool.self, forKey: .sentThisSpell) ?? (lastLevel == .high)
        lastSent = try container.decodeIfPresent(Date.self, forKey: .lastSent)
        lastMatched = try container.decodeIfPresent(Bool.self, forKey: .lastMatched)
        lastMatchSent = try container.decodeIfPresent(Date.self, forKey: .lastMatchSent)
        quietPeak = try container.decodeIfPresent(QuietPeak.self, forKey: .quietPeak)
        predictions = try container.decodeIfPresent(DayAheadPredictions.self, forKey: .predictions) ?? DayAheadPredictions()
    }

    /// Writes the record, leaving out what it doesn't hold.
    ///
    /// - Throws: What `encoder` throws.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(lastLevel, forKey: .lastLevel)
        if sentThisSpell != (lastLevel == .high) {
            try container.encode(sentThisSpell, forKey: .sentThisSpell)
        }
        try container.encodeIfPresent(lastSent, forKey: .lastSent)
        try container.encodeIfPresent(lastMatched, forKey: .lastMatched)
        try container.encodeIfPresent(lastMatchSent, forKey: .lastMatchSent)
        try container.encodeIfPresent(quietPeak, forKey: .quietPeak)
        if !predictions.hours.isEmpty {
            try container.encode(predictions, forKey: .predictions)
        }
    }
}
