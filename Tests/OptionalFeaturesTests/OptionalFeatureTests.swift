import OptionalFeatures
import Testing

@Suite struct OptionalFeatureTests {
    // The raw values name the picks kept on people's devices, so none may change.
    @Test func eachFeatureKeepsItsIdentifier() {
        let expected = ["allWeatherChart"]

        let actual = OptionalFeature.allCases.map(\.rawValue)

        #expect(actual == expected)
    }

    @Test func theAllWeatherChartSaysItsNameWhatItDoesAndWhereItStands() {
        let sut = OptionalFeature.allWeatherChart
        let expected = [
            "All weather in one chart",
            "Shows pressure, temperature, humidity and air quality as lines over each other in one chart, on Home and in History. "
                + "Your sleep and heart rate variability join them when you share them in Health.",
            "On. Home shows it, and History opens on it.",
            "Off. Home shows the pressure alone, and History one chart at a time."
        ]

        let actual = [sut.title, sut.summary, sut.standing(isOn: true), sut.standing(isOn: false)]

        #expect(actual == expected)
    }
}
