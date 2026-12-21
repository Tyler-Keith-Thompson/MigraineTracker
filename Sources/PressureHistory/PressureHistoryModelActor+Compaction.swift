import BarometerService
import Foundation
import os
import SwiftData

// Charter D10: at most one reading a minute, readings kept as taken for 90 days, and the
// barometer's older ones kept for good as hourly summaries. The pass is idempotent: it removes and
// writes only what breaks those rules, so a second run, with nothing left to break them, writes
// nothing at all.
// The earliest reading of each source's minute is kept, as the recorder keeps (OncePerMinute) and
// the histogram counts. An hour is summed up once all of it is older than 90 days, so the hour the
// 90 days end in stays as taken until the next run after it ends; its readings are thinned to one a
// minute first, so a summary's count is the minutes that held a reading, whatever the recorder did
// before it kept one a minute. The weather source's readings are hourly already and stay as taken,
// but for those a later answer superseded: of the readings of an hour, the one the weather source
// settled on stays over its estimate of the hour in progress, and the one retrieved last over those
// retrieved before it (PressureReading.supersedes(_:)), so the provisional readings a fill kept go
// once their replacement is stored, never before.
// A summary already kept for an hour that gains barometer readings (a clock set back, or a later
// sync) is merged with them, weighted by its count, rather than replaced.
// Of an iPhone's and an iPad's barometer readings of one minute, thinning keeps the iPhone's, as
// every read takes it (PressureHistoryEntry+DeviceFamily.swift). An hour is summed up as one
// family's: the iPhone's readings and summaries of it when it holds any, the iPad's otherwise, and
// the other family's records of the hour are removed, so the summary, the hour's one data point,
// never mixes two places' pressures. Rejected: a summary for each family of an hour, two records
// kept for good where every read shows one.
// Each page is saved on its own, so a run cut short keeps what its finished pages did and the next
// run takes up the rest. Damaged records are left where they are, as reads leave them out, and so
// are readings and summaries whose pressures aren't finite (NaN or infinite): they take no minute
// from a finite reading and stay out of every summary's mean, lowest, highest and count, so no
// summary is ever written with a pressure that isn't a number. Reads give those back as they are.
extension PressureHistoryModelActor {
    private static let compactionLogger = Logger(subsystem: "PressureHistory", category: "PressureHistoryCompaction")

    /// How long readings are kept as taken: 90 days.
    static let keptAsTaken: TimeInterval = 90 * 24 * 3_600

    /// Thins every hour's readings to the earliest of each source's minute, and sums up the
    /// barometer's readings in hours that ended 90 days or more before `now`, a day of hours at a
    /// time.
    ///
    /// - Parameter now: The time the 90 days are counted back from.
    /// - Returns: What the run changed.
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read,
    ///   ``PressureHistoryError/wrongDataKey`` when a record was sealed under another key,
    ///   ``PressureHistoryError/cannotSave`` when a page's changes can't be written (the pages
    ///   before it keep theirs), or `CancellationError` when the task is cancelled between pages.
    nonisolated func compact(now: Date) async throws -> PressureHistoryCompaction {
        let summedUpBefore = SealedPressureReading.hour(of: now.addingTimeInterval(-Self.keptAsTaken))
        return try await DayPages.visit(
            .min ... .max,
            firstFiledHour: { try await self.firstFiledHour(in: $0) },
            page: { try await self.compact(filedIn: $0, summingUpBefore: summedUpBefore) }
        )
        .reduce(.unchanged) { $0.adding($1) }
    }

    /// Compacts the records filed in `hours`, summing up the barometer's readings in the hours
    /// before `summedUpBefore`, and saves the changes, if any.
    ///
    /// - Throws: ``PressureHistoryError/cannotFetch``, ``PressureHistoryError/wrongDataKey`` or
    ///   ``PressureHistoryError/cannotSave``.
    func compact(filedIn hours: ClosedRange<Int>, summingUpBefore summedUpBefore: Int) throws(PressureHistoryError) -> PressureHistoryCompaction {
        let filed = try records(filedIn: hours)
        let keys = try keys(identifiedBy: filed.keyIdentifiers)
        let dataKey = dataKey
        let readings = try Self.opened(filed.readings) { record throws(SealedRecordError) in
            try record.reading(openedWith: keys[record.keyIdentifier] ?? dataKey)
        }
        let summaries = try Self.opened(filed.summaries) { record throws(SealedRecordError) in
            try record.hourly(openedWith: keys[record.keyIdentifier] ?? dataKey)
        }
        let readingsByHour = Dictionary(grouping: readings.filter(\.value.hasFinitePressure), by: \.record.hour)
        let summariesByHour = Dictionary(
            grouping: summaries.filter { $0.value.source == .barometer && $0.value.hasFiniteFigures },
            by: \.record.hour
        )
        let change: PressureHistoryCompaction
        do throws(PressureHistoryError) {
            change = try stage(readingsByHour, summariesByHour, summingUpBefore: summedUpBefore)
        } catch {
            modelContext.rollback()
            throw error
        }
        guard change != .unchanged else { return .unchanged }
        do {
            try modelContext.save()
        } catch {
            // As for a failed append: unsaved changes would otherwise go out with the next save.
            modelContext.rollback()
            let error = error as NSError
            Self.compactionLogger.error("Saving a compaction failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
        return change
    }

    /// Stages the deletions and summaries that compact these records in the model context, unsaved.
    ///
    /// - Throws: ``PressureHistoryError/cannotSave`` when a summary can't be sealed.
    private func stage(
        _ readingsByHour: [Int: [OpenedRecord<SealedPressureReading, PressureReading>]],
        _ summariesByHour: [Int: [OpenedRecord<SealedHourlyPressure, HourlyPressure>]],
        summingUpBefore summedUpBefore: Int
    ) throws(PressureHistoryError) -> PressureHistoryCompaction {
        var change = PressureHistoryCompaction.unchanged
        for hour in Set(readingsByHour.keys).union(summariesByHour.keys).sorted() {
            let thinning = readingsByHour[hour, default: []].thinnedToEachSourcesMinute
            thinning.removed.forEach { modelContext.delete($0.record) }
            change = change.adding(PressureHistoryCompaction(thinnedReadings: thinning.removed.count, summarizedReadings: 0, summarizedHours: 0))
            guard hour < summedUpBefore else { continue }
            let allBarometer = thinning.kept.filter { $0.value.source == .barometer }
            let allEarlier = summariesByHour[hour, default: []]
            let family: DeviceFamily = allBarometer.contains { $0.value.deviceFamily == .iPhone }
                || allEarlier.contains { $0.value.deviceFamily == .iPhone } ? .iPhone : .iPad
            let barometer = allBarometer.filter { $0.value.deviceFamily == family }
            let earlier = allEarlier.filter { $0.value.deviceFamily == family }
            let displacedReadings = allBarometer.filter { $0.value.deviceFamily != family }
            let displacedSummaries = allEarlier.filter { $0.value.deviceFamily != family }
            displacedReadings.forEach { modelContext.delete($0.record) }
            displacedSummaries.forEach { modelContext.delete($0.record) }
            change = change.adding(PressureHistoryCompaction(
                thinnedReadings: displacedReadings.count,
                summarizedReadings: 0,
                summarizedHours: 0,
                displacedSummaries: displacedSummaries.count
            ))
            guard !barometer.isEmpty || earlier.count > 1,
                  let summary = HourlyPressure(
                      startingAt: hour,
                      summing: barometer.map(\.value),
                      with: earlier.map(\.value),
                      takenOn: family
                  )
            else { continue }
            modelContext.insert(try SealedHourlyPressure(summary, filedIn: hour, sealedWith: dataKey))
            barometer.forEach { modelContext.delete($0.record) }
            earlier.forEach { modelContext.delete($0.record) }
            change = change.adding(PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: barometer.count, summarizedHours: 1))
        }
        return change
    }
}

/// An hour's readings split into those thinning keeps and those it removes.
private struct Thinning {
    /// The earliest reading of each source's minute.
    let kept: [OpenedRecord<SealedPressureReading, PressureReading>]
    /// Every later one.
    let removed: [OpenedRecord<SealedPressureReading, PressureReading>]
}

extension [OpenedRecord<SealedPressureReading, PressureReading>] {
    // Of a source's readings of one minute, the iPhone's is kept over the iPad's; then, of readings
    // taken at the same moment, one that is settled is kept over one that is
    // provisional, then the one retrieved later, one with no time of retrieval last, as
    // PressureReading.supersedes(_:) says every reader takes it; then one with weather conditions
    // over one without, so a weather hour asked for again for its conditions keeps them, then one
    // with air quality over one without, so an hour asked for again for its air keeps it; then the
    // lower pressure, as the histogram counts it; of those with the same pressure too, one with a
    // location, then the lower latitude, then the lower longitude, then each condition in turn,
    // then each air quality value, then the ground's height, one that is there before one that
    // isn't and the lower before the higher. So which one stays never hangs on the order the store
    // returned them in.
    /// These readings split into the earliest of each source's minute, kept, and the rest.
    fileprivate var thinnedToEachSourcesMinute: Thinning {
        let ordered = sorted { $0.thinningOrder.precedes($1.thinningOrder) }
        var seen = Set<SourceMinute>()
        var kept: Self = []
        var removed: Self = []
        for reading in ordered {
            if seen.insert(SourceMinute(reading.value)).inserted {
                kept.append(reading)
            } else {
                removed.append(reading)
            }
        }
        return Thinning(kept: kept, removed: removed)
    }
}

extension OpenedRecord<SealedPressureReading, PressureReading> {
    /// Where the reading falls among its minute's: the iPhone's before the iPad's, then by time, then
    /// whether it is settled, then when it
    /// was retrieved, then whether it has conditions, then
    /// whether it has air quality, then pressure, then location, then the conditions, then the air
    /// quality, then the height.
    fileprivate var thinningOrder: ThinningOrder {
        ThinningOrder(
            isTheIPads: value.deviceFamily == .iPad,
            timestamp: value.timestamp.timeIntervalSinceReferenceDate,
            isProvisional: value.isProvisional,
            retrievedAt: value.retrievedAt?.timeIntervalSinceReferenceDate,
            kilopascals: value.pressure.converted(to: .kilopascals).value,
            location: value.location,
            conditions: value.conditions?.sealedValues,
            airQuality: value.airQuality?.sealedValues,
            elevation: value.elevation?.converted(to: .meters).value
        )
    }
}

// Not Comparable: its order is total over every bit pattern of the doubles, as IEEE's `<` isn't,
// so `==` would have to differ from the doubles' own.
/// Whether a reading is the iPad's, then its time, then whether it is settled, then when it was
/// retrieved, then whether it has
/// weather conditions, then whether it has air quality, then its pressure, then whether it has a
/// location and where, then its conditions, then its air quality, then its height: the order
/// thinning keeps the first of.
private struct ThinningOrder {
    /// Whether the reading was taken on an iPad.
    let isTheIPads: Bool
    /// Seconds since 2001, as `Date` keeps them.
    let timestamp: Double
    /// Whether the weather source gave it before its hour was over.
    let isProvisional: Bool
    /// When it was retrieved, in seconds since 2001, or nil when it has no time of retrieval.
    let retrievedAt: Double?
    let kilopascals: Double
    let location: Coordinate?
    /// Each condition in a fixed unit and order, or nil when the reading has none.
    let conditions: [Double?]?
    /// Each air quality value in a fixed unit and order, or nil when the reading has none.
    let airQuality: [Double?]?
    /// The ground's height in meters, or nil when the reading has none.
    let elevation: Double?

    /// Whether this reading comes before `other`: the iPhone's, then the earlier time, then a settled
    /// one, then the
    /// later retrieval, one with none last, then one with conditions, then
    /// one with air quality, then the lower pressure, then one with a location, then the lower
    /// latitude, then the lower longitude, then each condition, then each air quality value, then
    /// the height, one that is there first, then the lower.
    func precedes(_ other: Self) -> Bool {
        keys.lexicographicallyPrecedes(other.keys) { $0.totallyPrecedes($1) }
    }

    /// The fields in the order they decide, an absence after any value.
    private var keys: [Double] {
        // In parts, each typed, so the compiler checks each alone.
        let standing: [Double] = [isTheIPads ? 1 : 0, timestamp, isProvisional ? 1 : 0, retrievedAt.map { -$0 } ?? .infinity]
        let reading: [Double] = standing + [
            conditions == nil ? 1 : 0, airQuality == nil ? 1 : 0, kilopascals, location == nil ? 1 : 0, location?.latitude ?? 0,
            location?.longitude ?? 0
        ]
        let conditionKeys: [Double] = (conditions ?? []).flatMap { [$0 == nil ? 1 : 0, $0 ?? 0] }
        let airQualityKeys: [Double] = (airQuality ?? []).flatMap { [$0 == nil ? 1 : 0, $0 ?? 0] }
        return reading + conditionKeys + airQualityKeys + [elevation == nil ? 1 : 0, elevation ?? 0]
    }
}

extension Double {
    // IEEE's total order, so readings whose fields aren't numbers still sort the same way every time.
    /// Whether this value comes strictly before `other` in IEEE 754's total order.
    fileprivate func totallyPrecedes(_ other: Double) -> Bool {
        isTotallyOrdered(belowOrEqualTo: other) && !other.isTotallyOrdered(belowOrEqualTo: self)
    }
}

extension PressureReading {
    /// Whether the pressure is a number and not infinite.
    fileprivate var hasFinitePressure: Bool {
        pressure.converted(to: .kilopascals).value.isFinite
    }
}

extension HourlyPressure {
    /// Whether the mean, lowest and highest are all numbers and not infinite.
    fileprivate var hasFiniteFigures: Bool {
        [mean, minimum, maximum].allSatisfy { $0.converted(to: .kilopascals).value.isFinite }
    }
}

/// A source and a minute since 1970: what at most one kept reading may share.
private struct SourceMinute: Hashable {
    let source: PressureSource
    let minute: Int

    init(_ reading: PressureReading) {
        source = reading.source
        minute = OncePerMinute.minute(of: reading.timestamp)
    }
}

extension HourlyPressure {
    // The mean is weighted by count, so an earlier summary of 30 readings counts as those 30. The
    // location is the earlier summary's, else the earliest reading's that has one.
    /// The barometer's summary of the hour `hour`, from `readings` taken in it and the hour's
    /// `earlier` summaries, all taken on devices of `family`, or nil when there is nothing to sum up.
    fileprivate init?(
        startingAt hour: Int,
        summing readings: [PressureReading],
        with earlier: [HourlyPressure],
        takenOn family: DeviceFamily
    ) {
        let count = readings.count + earlier.reduce(0) { $0 + $1.count }
        let pressures = readings.map { $0.pressure.converted(to: .kilopascals).value }
        let lowest = pressures + earlier.map { $0.minimum.converted(to: .kilopascals).value }
        let highest = pressures + earlier.map { $0.maximum.converted(to: .kilopascals).value }
        guard count > 0, let minimum = lowest.min(), let maximum = highest.max() else { return nil }
        let total = pressures.reduce(0, +) + earlier.reduce(0) { $0 + $1.mean.converted(to: .kilopascals).value * Double($1.count) }
        self.init(
            start: Date(timeIntervalSince1970: Double(hour) * 3_600),
            mean: Measurement(value: total / Double(count), unit: .kilopascals),
            minimum: Measurement(value: minimum, unit: .kilopascals),
            maximum: Measurement(value: maximum, unit: .kilopascals),
            count: count,
            source: .barometer,
            location: earlier.lazy.compactMap(\.location).first
                ?? readings.sorted { $0.timestamp < $1.timestamp }.lazy.compactMap(\.location).first,
            deviceFamily: family
        )
    }
}
