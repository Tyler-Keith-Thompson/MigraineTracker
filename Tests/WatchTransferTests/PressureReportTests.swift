import BarometerService
import Foundation
import MigraineLog
import MigrainePrediction
import PressureTrend
import PressureUnits
import Testing
@testable import WatchTransfer

// What a report's context holds, worked out by hand: the hectopascals, the seconds since 2001 and the
// three-hour change in hectopascals, each the bits of its Double, most significant byte first, and
// the unit's name in UTF-8, and the main kind as JSON, its keys sorted. 1000.0 is 40 8F 40 00 …, 1.0 is
// 3F F0 …, -2.5 is C0 04 ….
@Suite
struct PressureReportTests {
    @Test func aReportCarriesItsPressureTimeChangeAndUnit() {
        let report = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
            unit: .hectopascals
        )
        let expected: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "threeHourChange": Data([0xC0, 0x04, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8),
            "mainKind": Data(#"{"kind":"migraine"}"#.utf8)
        ]

        let actual = report.applicationContext

        #expect(actual == expected)
    }

    @Test func aReportWithNoChangeCarriesNone() {
        let report = PressureReport(
            pressure: Measurement(value: 100, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: nil,
            unit: .inchesOfMercury
        )
        let expected: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("inchesOfMercury".utf8),
            "mainKind": Data(#"{"kind":"migraine"}"#.utf8)
        ]

        let actual = report.applicationContext

        #expect(actual == expected)
    }

    @Test func aContextLaidOutByHandReadsBackAsItsReport() throws {
        let context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "threeHourChange": Data([0xC0, 0x04, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8),
            "later": Data([1])
        ]
        let expected = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
            unit: .hectopascals
        )

        let actual = try PressureReport(applicationContext: context)

        #expect(actual == expected)
    }

    @Test(arguments: [Data("millibars".utf8), nil])
    func aUnitThisVersionDoesntKnowOrNoneReadsAsInchesOfMercury(unit: Data?) throws {
        var context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
        ]
        context["unit"] = unit
        let expected = PressureUnit.inchesOfMercury

        let actual = try PressureReport(applicationContext: context).unit

        #expect(actual == expected)
    }

    @Test(arguments: ["pressure", "time"])
    func aContextWithoutThePressureOrTheTimeThrowsMalformedUserInfo(missing: String) {
        var context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8)
        ]
        context[missing] = nil

        #expect(throws: MalformedUserInfo()) {
            try PressureReport(applicationContext: context)
        }
    }

    // Seven bytes, and a NaN (7F F8 …), in each numeric field.
    @Test(arguments: ["pressure", "time", "threeHourChange"], [Data([0x40, 0x8F, 0x40, 0, 0, 0, 0]), Data([0x7F, 0xF8, 0, 0, 0, 0, 0, 0])])
    func aNumberThatIsntEightBytesOrIsntFiniteThrowsMalformedUserInfo(field: String, bytes: Data) {
        var context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8)
        ]
        context[field] = bytes

        #expect(throws: MalformedUserInfo()) {
            try PressureReport(applicationContext: context)
        }
    }

    @Test func aPressureAndAChangeInOtherUnitsAreKeptInHectopascals() {
        let report = PressureReport(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 0),
            threeHourChange: Measurement(value: -0.25, unit: .kilopascals),
            unit: .hectopascals
        )
        let expectedPressure = UnitPressure.hectopascals
        let expectedChange = UnitPressure.hectopascals

        let actualPressure = report.pressure.unit
        let actualChange = report.threeHourChange?.unit

        #expect(actualPressure == expectedPressure)
        #expect(actualChange == expectedChange)
    }

    @Test(arguments: [(-2.0, PressureTendency.Trend.fallingFast), (-1.5, .falling), (0.5, .steady), (1.0, .rising)])
    func theTrendComesFromTheThreeHourChange(hectopascals: Double, expected: PressureTendency.Trend) {
        let report = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 0),
            threeHourChange: Measurement(value: hectopascals, unit: .hectopascals),
            unit: .hectopascals
        )

        let actual = report.trend

        #expect(actual == expected)
    }

    @Test func aReportWithNoChangeHasNoTrend() {
        let report = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 0),
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expected = PressureTendency.Trend.unknown

        let actual = report.trend

        #expect(actual == expected)
    }

    // Hourly weather readings, 1020 hPa three hours before 1017.5 hPa: a fall of 2.5 hPa.
    @Test func aReportOfReadingsIsTheNewestWeatherReadingWithItsThreeHourChange() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_019, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-2 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
        ]
        let expected = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
            unit: .inchesOfMercury
        )

        let actual = PressureReport(readings: readings, unit: .inchesOfMercury)

        #expect(actual == expected)
    }

    @Test func theBarometersReadingsAreLeftOutOfAReport() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3 * 3_600),
                source: .barometer
            ),
            PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather),
            PressureReading(pressure: Measurement(value: 843, unit: .hectopascals), timestamp: hour.addingTimeInterval(60), source: .barometer)
        ]
        let expected = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )

        let actual = PressureReport(readings: readings, unit: .hectopascals)

        #expect(actual == expected)
    }

    @Test func ofWeatherReadingsAtTheNewestMomentTheLowestIsReported() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather),
            PressureReading(pressure: Measurement(value: 1_016, unit: .hectopascals), timestamp: hour, source: .weather),
            PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: hour.addingTimeInterval(-60), source: .weather)
        ]
        let expected = Measurement(value: 1_016, unit: UnitPressure.hectopascals)

        let actual = PressureReport(readings: readings, unit: .hectopascals)?.pressure

        #expect(actual == expected)
    }

    @Test func readingsWithNoWeatherReadingMakeNoReport() {
        let readings = [
            PressureReading(pressure: Measurement(value: 843, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 0), source: .barometer)
        ]

        let actual = PressureReport(readings: readings, unit: .hectopascals)

        #expect(actual == nil)
    }

    @Test func noReadingsMakeNoReport() {
        let readings: [PressureReading] = []

        let actual = PressureReport(readings: readings, unit: .hectopascals)

        #expect(actual == nil)
    }

    @Test func aReportWithARiskCarriesItsLevelByName() {
        let report = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: nil,
            unit: .hectopascals,
            risk: .moderate
        )
        let expected: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8),
            "risk": Data("moderate".utf8),
            "mainKind": Data(#"{"kind":"migraine"}"#.utf8)
        ]

        let actual = report.applicationContext

        #expect(actual == expected)
    }

    @Test func aContextWithARiskReadsBackWithIt() throws {
        let context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8),
            "risk": Data("high".utf8)
        ]
        let expected = RiskLevel.high

        let actual = try PressureReport(applicationContext: context).risk

        #expect(actual == expected)
    }

    // An iPhone app from before the risk sends no risk; one from later may send a level this version
    // doesn't know. Neither is an error.
    @Test(arguments: [Data("extreme".utf8), Data([0xFF]), nil])
    func aContextWithNoRiskOrOneThisVersionDoesNotKnowReadsAsNoRisk(risk: Data?) throws {
        var context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8)
        ]
        context["risk"] = risk
        let expected = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: nil,
            unit: .hectopascals
        )

        let actual = try PressureReport(applicationContext: context)

        #expect(actual == expected)
        #expect(actual.risk == nil)
    }

    @Test func aReportOfReadingsCarriesTheRiskGiven() {
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: Date(timeIntervalSinceReferenceDate: 3_600),
                source: .weather
            )
        ]
        let expected = RiskLevel.low

        let actual = PressureReport(readings: readings, unit: .hectopascals, risk: .low)?.risk

        #expect(actual == expected)
    }

    @Test func aReportWithAnotherMainKindCarriesItAsJSON() {
        let report = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: nil,
            unit: .hectopascals,
            mainKind: .jointPain(.hands)
        )
        let expected = Data(#"{"kind":"jointPain","where":"hands"}"#.utf8)

        let actual = report.applicationContext["mainKind"]

        #expect(actual == expected)
    }

    @Test(arguments: [
        PainKind.migraine,
        .headache,
        .jointPain(nil),
        .backPain,
        .other(name: try PainName("Sinus pain"))
    ] as [PainKind])
    func everyMainKindReadsBackFromItsContext(kind: PainKind) throws {
        let expected = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            threeHourChange: nil,
            unit: .hectopascals,
            mainKind: kind
        )

        let actual = try PressureReport(applicationContext: expected.applicationContext)

        #expect(actual == expected)
    }

    // An iPhone app from before kinds sends none; one from later may send a kind this version
    // doesn't know. Neither is an error, and the watch logs migraines.
    @Test(arguments: [Data(#"{"kind":"toothache"}"#.utf8), Data([0xFF]), nil])
    func aContextWithNoMainKindOrOneThisVersionCannotReadReadsAsMigraine(kind: Data?) throws {
        var context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8)
        ]
        context["mainKind"] = kind
        let expected = PainKind.migraine

        let actual = try PressureReport(applicationContext: context).mainKind

        #expect(actual == expected)
    }

    @Test func aReportOfReadingsCarriesTheMainKindGiven() {
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: Date(timeIntervalSinceReferenceDate: 3_600),
                source: .weather
            )
        ]
        let expected = PainKind.backPain

        let actual = PressureReport(readings: readings, unit: .hectopascals, mainKind: .backPain)?.mainKind

        #expect(actual == expected)
    }

    @Test func aReportTellsWhenItWasSent() throws {
        let hour = Date(timeIntervalSinceReferenceDate: 1)
        let report = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high,
            mainKind: .headache
        )
        let expected = PressureReport(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high,
            mainKind: .headache,
            sentAt: Date(timeIntervalSinceReferenceDate: 1)
        )

        let sent = report.sent(at: Date(timeIntervalSinceReferenceDate: 1))
        let actual = try PressureReport(applicationContext: sent.applicationContext)

        #expect(sent == expected)
        #expect(actual == expected)
        #expect(sent.applicationContext["sentAt"] == Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]))
    }

    // As an iPhone app from before reports said when they were sent writes it.
    @Test func aContextThatDoesNotSayWhenItWasSentReadsWithoutIt() throws {
        let context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8)
        ]

        let actual = try PressureReport(applicationContext: context)

        #expect(actual.sentAt == nil)
    }

    @Test func aContextWhoseTimeOfSendingIsNoTimeThrowsMalformedUserInfo() {
        let context: [String: Data] = [
            "pressure": Data([0x40, 0x8F, 0x40, 0, 0, 0, 0, 0]),
            "time": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "unit": Data("hectopascals".utf8),
            "sentAt": Data([1])
        ]

        #expect(throws: MalformedUserInfo.self) {
            try PressureReport(applicationContext: context)
        }
    }

    @Test func aReportIsToldFromAReceipt() {
        #expect(PressureReport.isReport(["pressure": Data()]))
        #expect(!PressureReport.isReport(MigraineReceipt(id: UUID()).userInfo))
    }
}
