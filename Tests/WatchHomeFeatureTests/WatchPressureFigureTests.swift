#if os(watchOS)
import BarometerService
import Foundation
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WatchTransfer
@testable import WatchHomeFeature

@MainActor
struct WatchPressureFigureTests {
    // Both layouts, the unit beside the digits and under them, hold the digits.
    @Test(arguments: [(PressureUnit.inchesOfMercury, "29.65"), (.hectopascals, "1004")])
    func thePressuresDigitsNeverTakeASecondLine(unit: PressureUnit, digits: String) throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 29.65, unit: .inchesOfMercury),
            timestamp: hour,
            threeHourChange: nil,
            unit: unit
        )
        let label = WatchPressureLabel(
            .report(report, barometer: nil, now: hour),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: .gmt
        )
        let expected = [true, true]
        let sut = WatchPressureFigure(label: label, trendColor: .watchFront)

        let actual = try sut.inspect().findAll(ViewType.Text.self).filter { try $0.string() == digits }.map { try $0.fixedSize().horizontal }

        #expect(actual == expected)
    }
}
#endif
