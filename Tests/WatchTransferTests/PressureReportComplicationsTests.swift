import Foundation
import MigraineLog
import MigrainePrediction
import PressureUnits
import Testing
import WatchTransfer

// Which report changes what the complications show; PressureWidgetFeatureTests holds the answer to the
// words the faces draw.
@Suite
struct PressureReportComplicationsTests {
    @Test func anotherPressureAndHourAloneChangeNothing() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_016, unit: .hectopascals),
            timestamp: hour.addingTimeInterval(3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(!actual)
    }

    @Test func aChangeThatRoundsTheSameChangesNothing() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.36, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(!actual)
    }

    @Test func aChangeThatRoundsApartChangesThem() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(actual)
    }

    // Falling, then falling fast, both written -2.0 hPa.
    @Test func anotherTrendOverTheSameRoundedChangeChangesThem() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -1.99, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.0, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(actual)
    }

    @Test func anotherUnitChangesThem() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .inchesOfMercury,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(actual)
    }

    // Both changes are zero, written 0.0 hPa and 0.00 inHg.
    @Test func anotherUnitWithNoChangeInItChangesTheUnitAlone() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: 0, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: 0, unit: .hectopascals),
            unit: .inchesOfMercury,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(actual)
    }

    @Test func anotherUnitWithoutAChangeToWriteChangesNothing() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .inchesOfMercury,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(!actual)
    }

    @Test func anotherRiskChangesThem() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(actual)
    }

    @Test func theSameRiskForAnotherKindChangesThem() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high,
            mainKind: .migraine
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high,
            mainKind: .jointPain(nil)
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(actual)
    }

    @Test func anotherKindWithoutARiskChangesNothing() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: nil,
            mainKind: .migraine
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: nil,
            mainKind: .jointPain(nil)
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3_600))

        #expect(!actual)
    }

    @Test func newerWeatherOverThreeHoursOnChangesThem() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_016, unit: .hectopascals),
            timestamp: hour.addingTimeInterval(3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3 * 3_600 + 1))

        #expect(actual)
    }

    @Test func newerWeatherAtThreeHoursChangesNothing() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_016, unit: .hectopascals),
            timestamp: hour.addingTimeInterval(3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(3 * 3_600))

        #expect(!actual)
    }

    @Test func theSameWeatherOverThreeHoursOnChangesNothing() {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let shown = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let sut = PressureReport(
            pressure: Measurement(value: 1_017.5, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )

        let actual = sut.changesComplications(showing: shown, at: hour.addingTimeInterval(4 * 3_600))

        #expect(!actual)
    }

    @Test func anyReportChangesAFaceThatShowsNone() {
        let sut = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: nil,
            unit: .hectopascals
        )

        let actual = sut.changesComplications(showing: nil, at: Date(timeIntervalSince1970: 1_797_346_800))

        #expect(actual)
    }
}
