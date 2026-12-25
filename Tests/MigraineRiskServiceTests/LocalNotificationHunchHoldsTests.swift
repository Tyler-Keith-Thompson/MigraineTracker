import Foundation
import Hunches
import LocalNotificationsModule
import PressureUnits
import Testing
@testable import MigraineRiskService

// The words of the notification that a hunch holds, hand-worked from the owner's hunch: 29.6 inHg or
// lower at sea level, the temperature down 20 °F over 24 hours and the humidity up 20 points over 24.
struct LocalNotificationHunchHoldsTests {
    @Test func theOwnersHunchReadsInInchesAndFahrenheit() throws {
        let hunch = try Hunch(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!, conditions: [
            HunchCondition(
                series: .weatherPressure,
                measure: .level,
                direction: .atOrBelow,
                threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
            ),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
            HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
        ])
        let expected = LocalNotification(
            identifier: "hunchHolds:00000000-0000-0000-0000-00000000000A",
            title: "Your hunch holds now",
            body: "Pressure 29.6 inHg or lower · temperature down 20 °F over 24 h · humidity up 20 pts over 24 h"
        )

        let actual = LocalNotification.hunchHolds(
            hunch,
            now: true,
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US")
        )

        #expect(actual == expected)
    }

    @Test func aHunchAheadReadsInHectopascalsAndCelsius() throws {
        let hunch = try Hunch(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!, conditions: [
            HunchCondition(series: .barometer, measure: .threeHourChange, direction: .atOrBelow, threshold: 2.5),
            HunchCondition(series: .temperature, measure: .level, direction: .atOrAbove, threshold: 30),
            HunchCondition(series: .usAirQualityIndex, measure: .level, direction: .atOrAbove, threshold: 101)
        ])
        let expected = LocalNotification(
            identifier: "hunchHolds:00000000-0000-0000-0000-00000000000B",
            title: "Your hunch holds in the forecast",
            body: "Barometer down 2.5 hPa over 3 h · temperature 30 °C or higher · air quality index 101 or higher"
        )

        let actual = LocalNotification.hunchHolds(
            hunch,
            now: false,
            pressureUnit: .hectopascals,
            temperatureUnit: .celsius,
            locale: Locale(identifier: "en_US")
        )

        #expect(actual == expected)
    }

    // A level converts as a temperature, with its offset: 0 °C is 32 °F; humidity's level is a
    // percentage.
    @Test func aTemperatureLevelConvertsWithItsOffsetAndHumidityIsAPercentage() throws {
        let hunch = try Hunch(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!, conditions: [
            HunchCondition(series: .temperature, measure: .level, direction: .atOrBelow, threshold: 0),
            HunchCondition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: 85)
        ])
        let expected = "Temperature 32 °F or lower · humidity 85% or higher"

        let actual = LocalNotification.hunchHolds(
            hunch,
            now: true,
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US")
        ).body

        #expect(actual == expected)
    }
}
