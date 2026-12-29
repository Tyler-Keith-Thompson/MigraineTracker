import Testing
@testable import HistoryFeature

// The widths are PressureTimeline's: minutes, 1, 2, 3, 6 and 12 hours, then whole days.
@Suite struct PointAverageTests {
    @Test(arguments: [
        (0, nil), (60, nil), (1_800, nil), (3_600, nil), (7_200, "2-hour averages"), (10_800, "3-hour averages"),
        (21_600, "6-hour averages"), (43_200, "12-hour averages"), (86_400, "Daily averages"), (172_800, "2-day averages"),
        (604_800, "7-day averages")
    ] as [(Double, String?)])
    func onlyAPointOfMoreThanAnHourIsAnAverage(width: Double, expected: String?) {
        let actual = PointAverage(over: width)?.words

        #expect(actual == expected)
    }
}
