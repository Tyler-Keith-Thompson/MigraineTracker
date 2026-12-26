import BarometerService
import Foundation
import MigraineLog
import MigrainePrediction
import PressureTrend
import PressureUnits

// The context holds a key per field: the pressure and the time as their Doubles' bits
// (Double+Bytes.swift), the change likewise when there is one, and the unit by name. A unit this
// version doesn't know, from a later iPhone app, reads as no pick, as the iPhone's own preference
// does, and keys it doesn't know are ignored. The three-hour change travels rather than the trend, so
// the watch words the change in the person's unit and the trend can't disagree with it; the
// twenty-four-hour change stays on the iPhone, as the watch has no room for it. The migraine risk
// travels by its level's name, and a report without one, from an iPhone app before the risk, or a
// name this version doesn't know, reads as no risk. The person's main kind of pain travels as the
// JSON PainKind writes, with the report rather than in a setting of the watch's own, since the watch
// can't read the iPhone's defaults and has no screen for settings; a report without one, from an
// iPhone app before kinds, or one this version can't read, reads as a migraine, as the preference
// reads no pick. When the iPhone sent it travels as the time does; a report without it, from an iPhone
// app before it, has none.
/// What the iPhone tells the watch to show of the weather: its newest sea-level pressure, when that
/// was, the change over the three hours before it, the unit the person shows pressure in, the
/// migraine risk for the next 24 hours, and when the iPhone sent it.
public struct PressureReport: Sendable, Hashable {
    /// The weather source's newest sea-level pressure, in hectopascals.
    public let pressure: Measurement<UnitPressure>
    /// When that pressure was for.
    public let timestamp: Date
    /// The change over the three hours before ``timestamp``, in hectopascals, or `nil` when the
    /// readings can't tell.
    public let threeHourChange: Measurement<UnitPressure>?
    /// The unit the person picked on the iPhone.
    public let unit: PressureUnit
    /// The migraine risk for the next 24 hours, or `nil` when the iPhone has none to tell.
    public let risk: RiskLevel?
    /// The kind of pain the person picked on the iPhone as the one they log most, which the watch's
    /// button logs.
    public let mainKind: PainKind
    /// When the iPhone sent the report, by its clock, or `nil` before it is sent and for one from an
    /// iPhone app that doesn't say.
    public let sentAt: Date?

    /// Whether the pressure is rising, steady or falling, from ``threeHourChange``.
    public var trend: PressureTendency.Trend {
        PressureTendency.Trend(threeHourChange: threeHourChange?.value)
    }

    /// A report of `pressure` at `timestamp`, changed by `threeHourChange` over the three hours
    /// before, for a person who shows pressure in `unit` and logs `mainKind` most, with a migraine
    /// risk of `risk`.
    ///
    /// - Parameters:
    ///   - pressure: The sea-level pressure, in any unit of pressure.
    ///   - timestamp: When the pressure was for.
    ///   - threeHourChange: The change over the three hours before, in any unit of pressure, or `nil`
    ///     when it isn't known.
    ///   - unit: The unit the person shows pressure in.
    ///   - risk: The migraine risk for the next 24 hours; none unless given.
    ///   - mainKind: The kind of pain the watch's button logs; a migraine unless given.
    ///   - sentAt: When the iPhone sent the report; none unless given.
    public init(
        pressure: Measurement<UnitPressure>,
        timestamp: Date,
        threeHourChange: Measurement<UnitPressure>?,
        unit: PressureUnit,
        risk: RiskLevel? = nil,
        mainKind: PainKind = .migraine,
        sentAt: Date? = nil
    ) {
        self.pressure = pressure.converted(to: .hectopascals)
        self.timestamp = timestamp
        self.threeHourChange = threeHourChange?.converted(to: .hectopascals)
        self.unit = unit
        self.risk = risk
        self.mainKind = mainKind
        self.sentAt = sentAt
    }

    /// The same report, sent at `date`.
    ///
    /// - Parameter date: When the iPhone sends it.
    /// - Returns: The report with `date` as its ``sentAt``.
    public func sent(at date: Date) -> PressureReport {
        PressureReport(
            pressure: pressure,
            timestamp: timestamp,
            threeHourChange: threeHourChange,
            unit: unit,
            risk: risk,
            mainKind: mainKind,
            sentAt: date
        )
    }

    // Of several readings at the newest moment, the one no other supersedes, then the lowest, as
    // the history keeps when it thins them (PressureHistoryStore.compact(now:)).
    /// The report `readings` make: the weather source's newest, with the change PressureTendency
    /// finds over the three hours before it, or `nil` when none of them is the weather source's.
    ///
    /// - Parameters:
    ///   - readings: Readings of any source, in any order; only the weather source's count.
    ///   - unit: The unit the person shows pressure in.
    ///   - risk: The migraine risk for the next 24 hours; none unless given.
    ///   - mainKind: The kind of pain the watch's button logs; a migraine unless given.
    /// - Complexity: O(*n* log *n*) for *n* readings.
    public init?(readings: some Sequence<PressureReading>, unit: PressureUnit, risk: RiskLevel? = nil, mainKind: PainKind = .migraine) {
        // An hour's estimate gives way to its settled reading, as on the iPhone's screens.
        let weather = readings.removingSuperseded().filter { $0.source == .weather }
        guard let newest = weather.min(by: { ($1.timestamp, $0.pressure) < ($0.timestamp, $1.pressure) }) else {
            return nil
        }
        self.init(
            pressure: newest.pressure,
            timestamp: newest.timestamp,
            threeHourChange: PressureTendency(readings: weather, at: newest.timestamp).threeHourChange,
            unit: unit,
            risk: risk,
            mainKind: mainKind
        )
    }

    /// The report `context` holds, as ``applicationContext`` wrote it.
    ///
    /// A unit this version doesn't know, or none, reads as inches of mercury, a risk this version
    /// doesn't know, or none, as no risk, a main kind it can't read, or none, as a migraine, a report
    /// without a time of sending as one that doesn't say, and keys it doesn't know are ignored.
    ///
    /// - Parameter context: The context a watch session received.
    /// - Throws: ``MalformedUserInfo`` when `context` lacks the pressure or the time, or holds a
    ///   number that isn't 8 bytes or isn't finite.
    public init(applicationContext context: [String: Data]) throws(MalformedUserInfo) {
        guard let hectopascals = context[Key.pressure].flatMap(Double.init(bigEndianBytes:)),
              let seconds = context[Key.time].flatMap(Double.init(bigEndianBytes:))
        else { throw MalformedUserInfo() }
        let change: Measurement<UnitPressure>?
        if let bytes = context[Key.threeHourChange] {
            guard let value = Double(bigEndianBytes: bytes) else { throw MalformedUserInfo() }
            change = Measurement(value: value, unit: .hectopascals)
        } else {
            change = nil
        }
        let sentAt: Date?
        if let bytes = context[Key.sentAt] {
            guard let seconds = Double(bigEndianBytes: bytes) else { throw MalformedUserInfo() }
            sentAt = Date(timeIntervalSinceReferenceDate: seconds)
        } else {
            sentAt = nil
        }
        self.init(
            pressure: Measurement(value: hectopascals, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: seconds),
            threeHourChange: change,
            unit: context[Key.unit].flatMap { String(bytes: $0, encoding: .utf8) }.flatMap(PressureUnit.init(rawValue:)) ?? .inchesOfMercury,
            risk: context[Key.risk].flatMap { String(bytes: $0, encoding: .utf8) }.flatMap(RiskLevel.init(rawValue:)),
            mainKind: context[Key.mainKind].flatMap { try? JSONDecoder().decode(PainKind.self, from: $0) } ?? .migraine,
            sentAt: sentAt
        )
    }

    /// The context that carries this report to the watch: the pressure, the time, the unit, the main
    /// kind, and the change, the risk and when it was sent when they are known.
    public var applicationContext: [String: Data] {
        var context = [
            Key.pressure: pressure.value.bigEndianBytes,
            Key.time: timestamp.timeIntervalSinceReferenceDate.bigEndianBytes,
            Key.unit: Data(unit.rawValue.utf8)
        ]
        context[Key.threeHourChange] = threeHourChange?.value.bigEndianBytes
        context[Key.risk] = risk.map { Data($0.rawValue.utf8) }
        // Sorted, so the same report is always the same bytes. Encoding a kind can't fail: it is
        // strings under fixed keys; were it to, the watch would read a migraine.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        context[Key.mainKind] = try? encoder.encode(mainKind)
        context[Key.sentAt] = sentAt?.timeIntervalSinceReferenceDate.bigEndianBytes
        return context
    }

    /// Whether `userInfo` is meant to hold a report, whether or not it holds one that reads.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Returns: `true` when it has a report's pressure.
    package static func isReport(_ userInfo: [String: Data]) -> Bool {
        userInfo[Key.pressure] != nil
    }

    /// The keys a report's context holds each field under.
    private enum Key {
        static let pressure = "pressure"
        static let time = "time"
        static let threeHourChange = "threeHourChange"
        static let unit = "unit"
        static let risk = "risk"
        static let mainKind = "mainKind"
        static let sentAt = "sentAt"
    }
}
