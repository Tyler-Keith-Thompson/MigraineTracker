import Foundation

// The weather source answers for the hour in progress with an estimate it revises once the hour is
// over, so the app keeps a reading of that hour as soon as it asks (the home screen shows it) and
// asks again once the hour has ended. The history then holds both for a while, and every reader has
// to take the same one: the rule lives here, beside the reading, rather than in each reader.
// A reading with no time of retrieval, kept before the app noted it, counts as settled, so the
// history isn't asked for again wholesale, and as retrieved before any reading that has one. So an
// estimate a device on an earlier version syncs in holds its hour too; that lasts only until every
// device updates. The time of retrieval is the device's own clock at the fill: one running fast can
// mark an estimate settled. Accepted over trusting the response's Date header, which needs a
// transport change for an error of minutes in one hour's value.
// Rejected: replacing the provisional reading in the history when the settled one arrives, which a
// fill that fails between the two writes would lose, and readers that each pick their own way.
// The barometer's readings follow the same rule a minute at a time, as the history keeps one
// reading a minute (OncePerMinute): of an iPhone's and an iPad's readings of one minute, the
// iPhone's stands, as the iPhone is the device the person carries; a minute only the iPad recorded
// keeps the iPad's. Two readings of one family in a minute both stand, as before.
extension PressureReading {
    /// Whether the reading was retrieved before its hour was over, so it holds the source's estimate
    /// of an hour still in progress, which a later answer may revise.
    ///
    /// The hour is the whole GMT hour ``timestamp`` falls in. A reading with no ``retrievedAt`` is
    /// never provisional.
    public var isProvisional: Bool {
        guard let retrievedAt else { return false }
        return retrievedAt < endOfHour
    }

    /// The end of the whole GMT hour ``timestamp`` falls in.
    public var endOfHour: Date {
        Date(timeIntervalSince1970: ((timestamp.timeIntervalSince1970 / 3_600).rounded(.down) + 1) * 3_600)
    }

    /// Whether this reading replaces `other`: both from the same source at the same moment, and this
    /// one settled where `other` is provisional, or retrieved later with both alike; or both the
    /// barometer's in the same minute, this one the iPhone's and `other` the iPad's
    /// (``deviceFamily``).
    ///
    /// A reading with no ``retrievedAt`` counts as retrieved before every reading that has one. The
    /// minute is the whole minute since 1970 ``timestamp`` falls in. A reading whose pressure isn't
    /// a finite number neither replaces nor is replaced.
    public func supersedes(_ other: PressureReading) -> Bool {
        // Two indices, so two readings whose times aren't numbers share no moment.
        Moment(self, at: 0) == Moment(other, at: 1) && other.standing.precedes(standing)
    }

    /// How the reading stands among those of its source and moment: the iPhone's over the iPad's,
    /// then settled over provisional, then the later retrieval.
    fileprivate var standing: Standing {
        Standing(
            isTheIPads: deviceFamily == .iPad,
            isSettled: !isProvisional,
            retrievedAt: retrievedAt?.timeIntervalSinceReferenceDate ?? -.infinity
        )
    }
}

// IEEE's total order rather than `<` for the time, so a time that isn't a number still ranks one
// way every time, and the highest standing of a moment is the same whatever order its readings come
// in.
/// How a reading stands among those of its source and moment: whether it is the iPad's, then whether
/// it is settled, then when it was retrieved, in seconds since 2001, minus infinity for a reading with
/// no time of retrieval.
private struct Standing {
    let isTheIPads: Bool
    let isSettled: Bool
    let retrievedAt: Double

    /// Whether this standing is below `other`'s: the iPad's where `other` isn't, or alike in that and
    /// provisional where `other` is settled, or alike in both and retrieved earlier.
    func precedes(_ other: Standing) -> Bool {
        guard isTheIPads == other.isTheIPads else { return !other.isTheIPads }
        guard isSettled == other.isSettled else { return !isSettled }
        return retrievedAt.isTotallyOrdered(belowOrEqualTo: other.retrievedAt) && !other.retrievedAt.isTotallyOrdered(belowOrEqualTo: retrievedAt)
    }
}

// A time that isn't a number is no moment another reading shares, as `Date`'s `==` says, so such a
// reading stands alone. So does a reading whose pressure isn't a finite number: the history's
// compaction passes such readings over when it keeps one a minute, so on read too one neither
// displaces a reading nor gives way to one. The barometer's moment is its minute, counted from 1970 as OncePerMinute
// counts it in PressureHistory; every other source's is its exact time.
/// The readings that may supersede one another: those of one source at one moment, the barometer's
/// moment its minute.
private enum Moment: Hashable {
    case shared(PressureSource, TimeInterval)
    case minute(Double)
    case alone(Int)

    init(_ reading: PressureReading, at index: Int) {
        let time = reading.timestamp.timeIntervalSinceReferenceDate
        if time.isNaN || !reading.pressure.value.isFinite {
            self = .alone(index)
        } else if reading.source == .barometer {
            self = .minute((reading.timestamp.timeIntervalSince1970 / 60).rounded(.down))
        } else {
            self = .shared(reading.source, time)
        }
    }
}

extension Sequence<PressureReading> {
    /// These readings without those another of them supersedes (``PressureReading/supersedes(_:)``),
    /// in the order they came.
    ///
    /// Of the readings of one source and moment, every one of the highest standing stays, so readings
    /// alike in it (the barometer's, a copy of a reading carrying more) are left for the reader to
    /// choose between as it did before.
    ///
    /// - Complexity: O(*n*) for *n* readings.
    public func removingSuperseded() -> [PressureReading] {
        removingSupersededReadings { $0 }
    }
}

extension Sequence {
    /// These elements without those whose reading another element's reading supersedes
    /// (``PressureReading/supersedes(_:)``), in the order they came.
    ///
    /// - Parameter reading: The reading an element holds, or nil for one that holds none, which
    ///   always stays.
    /// - Returns: The elements whose reading no other supersedes, and those holding none.
    /// - Complexity: O(*n*) for *n* elements.
    public func removingSupersededReadings(_ reading: (Element) throws -> PressureReading?) rethrows -> [Element] {
        let elements = try map { ($0, try reading($0)) }
        var highest: [Moment: Standing] = [:]
        for (index, (_, held)) in elements.enumerated() {
            guard let held else { continue }
            let moment = Moment(held, at: index)
            if let kept = highest[moment], !kept.precedes(held.standing) { continue }
            highest[moment] = held.standing
        }
        return elements.enumerated().compactMap { index, element in
            guard let held = element.1 else { return element.0 }
            let top = highest[Moment(held, at: index)] ?? held.standing
            return held.standing.precedes(top) ? nil : element.0
        }
    }
}
