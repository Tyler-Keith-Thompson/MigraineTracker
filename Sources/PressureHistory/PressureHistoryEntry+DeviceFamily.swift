import BarometerService
import Foundation

// The history's barometer series is one, merged from every device that records it, data point by
// data point: of a minute both an iPhone and an iPad recorded, the iPhone's reading stands, as the
// iPhone is the device the person carries, and a minute only the iPad recorded keeps the iPad's.
// Past 90 days an hour is one data point, its summary (HourlyPressure), so the hour goes the same
// way: an iPad's summary stands only for an hour of which the iPhone kept nothing, and an iPad's
// reading not at all in an hour the iPhone's summary holds. The rule lives here, beside the
// entries, so the store's reads and every reader's removingSuperseded() take the same entries;
// compaction follows it on the records it keeps (PressureHistoryModelActor+Compaction.swift).
// A time that isn't a number is no minute or hour another entry shares, so such an entry stays.
// An iPhone entry whose pressure (or a summary's mean, lowest or highest) isn't a finite number
// displaces nothing: compaction passes such records over when it picks an hour's family, so a read
// that let one decide would hide an iPad summary compaction kept as the hour's only one.
extension Sequence<PressureHistoryEntry> {
    /// These entries, in the order they came, without the iPad's barometer entries the iPhone's
    /// displace: an iPad reading of a minute an iPhone reading shares or of an hour an iPhone
    /// summary holds, and an iPad summary of an hour that holds any of the iPhone's barometer
    /// entries. An iPhone entry whose figures aren't all finite displaces nothing.
    ///
    /// - Complexity: O(*n*) for *n* entries.
    func removingTheIPadsWhereTheIPhoneRecorded() -> [PressureHistoryEntry] {
        let entries = Array(self)
        var minutes = Set<Int>()
        var hours = Set<Int>()
        var summedUpHours = Set<Int>()
        for entry in entries where entry.isTheIPhonesBarometer && entry.timestamp.timeIntervalSince1970.isFinite && entry.hasFiniteFigures {
            hours.insert(SealedPressureReading.hour(of: entry.timestamp))
            switch entry {
            case .reading: minutes.insert(OncePerMinute.minute(of: entry.timestamp))
            case .hourly: summedUpHours.insert(SealedPressureReading.hour(of: entry.timestamp))
            }
        }
        return entries.filter { entry in
            guard entry.isTheIPadsBarometer, entry.timestamp.timeIntervalSince1970.isFinite else { return true }
            let hour = SealedPressureReading.hour(of: entry.timestamp)
            return switch entry {
            case .reading: !minutes.contains(OncePerMinute.minute(of: entry.timestamp)) && !summedUpHours.contains(hour)
            case .hourly: !hours.contains(hour)
            }
        }
    }
}

extension PressureHistoryEntry {
    /// Whether the entry is a reading or a summary of the barometer's taken on an iPhone.
    fileprivate var isTheIPhonesBarometer: Bool {
        reading.source == .barometer && reading.deviceFamily == .iPhone
    }

    /// Whether the entry is a reading or a summary of the barometer's taken on an iPad.
    fileprivate var isTheIPadsBarometer: Bool {
        reading.source == .barometer && reading.deviceFamily == .iPad
    }

    /// Whether the reading's pressure, or the summary's mean, lowest and highest, are all finite.
    fileprivate var hasFiniteFigures: Bool {
        let figures = switch self {
        case .reading(let reading): [reading.pressure]
        case .hourly(let hourly): [hourly.mean, hourly.minimum, hourly.maximum]
        }
        return figures.allSatisfy { $0.converted(to: .kilopascals).value.isFinite }
    }
}

// An iPad's entry is left out only where it was provably somewhere else than the iPhone: its own
// location and the iPhone's nearest located barometer fix within the hour (LocationFixes) both known
// and more than 2 km apart (Coordinate.isSamePlace(as:)), as an iPad left at home reads the air
// there, at its own height, while the person carries the iPhone. An iPad reading with no location,
// or with no iPhone fix near it in time (the iPhone records only while Home shows, location may be
// off, and some people have only an iPad), is kept: the barometer's changes never cross device
// families, so a reading kept without a fix can't make a change that isn't the weather, and
// dropping it would lose most of an iPad's readings. The records stay in the store and sync; only
// reads leave them out, as a read sees the hour either side of what it returns, where a reader's
// slice of entries would not.
extension Sequence<PressureHistoryEntry> {
    /// These entries, in the order they came, without the iPad's barometer entries known to be
    /// taken elsewhere than the iPhone: those whose location isn't the same place as the iPhone's
    /// nearest located barometer entry within ``/BarometerService/LocationFixes/window``. An iPad
    /// entry without a location, or with no such iPhone entry, stays.
    ///
    /// - Complexity: O(*n* log *n*) for *n* entries.
    func removingTheIPadsAwayFromTheIPhone() -> [PressureHistoryEntry] {
        let entries = Array(self)
        let iPhoneFixes = LocationFixes(entries.compactMap { entry in
            guard entry.isTheIPhonesBarometer, let location = entry.reading.location else { return nil }
            return (entry.timestamp, location)
        })
        return entries.filter { entry in
            guard entry.isTheIPadsBarometer,
                  let location = entry.reading.location,
                  let iPhone = iPhoneFixes.nearest(to: entry.timestamp)
            else { return true }
            return location.isSamePlace(as: iPhone)
        }
    }
}
