import BarometerService
import Foundation
import MigraineLog
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// How tall the compact held callout is, measured by the hosting controller at the default text
// size, 234 points wide, as over an iPhone's plot. A pressure's callout heads with its change beside
// ×, a row as tall as ×'s 44-point target, then what started, 4 points under it. A condition's has
// no change, so what started takes the line beside ×, and the callout is shorter than a pressure's
// at the same moment by that row and its gap alone: × adds no height of its own above "All
// readings". The weather reads 1010 hPa and 10 °C an hour from 9:00 AM to 2:00 PM UTC, Dec 15,
// 2026; the forecast 1008 hPa and 9 °C from 3:00 PM to 8:00 PM.
@MainActor
@Suite(.serialized)
struct MomentCalloutHeightTests {
    @Test func aConditionsHeldCalloutInThePastIsShorterThanAPressuresByTheChangeRowAlone() throws {
        let nine = Date(timeIntervalSince1970: 1_797_325_200)
        let weather = (0 ..< 6).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: nine.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 10, unit: .celsius))
            )
        }
        let entries = weather.map(PressureHistoryEntry.reading)
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            conditions: [ConditionTimeline(entries: entries, condition: .temperature(.celsius))],
            migraines: []
        )
        let moment = try #require(moments.moment(at: Date(timeIntervalSince1970: 1_797_339_600)))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let formatter = MomentFormatter(
            unit: .hectopascals,
            entries: [],
            locale: Locale(identifier: "en_US"),
            calendar: calendar,
            timeZone: calendar.timeZone,
            barometerIsOnThisDevice: true,
            deviceName: "iPhone",
            filter: .all,
            logHoldsOtherKinds: false
        )
        let expectedDifference: CGFloat = 44 + 4
        let pressure = UIHostingController(
            rootView: MomentCallout(
                moment: moment, series: .pressure, sources: [.weather], conditions: [.temperature(.celsius)],
                formatter: formatter, isHeld: true, addMigraine: {}, addWords: "Add a migraine here", showsAll: .constant(false), clear: {}
            )
            .compact(true)
            .environment(\.dynamicTypeSize, .large)
        )
        let temperature = UIHostingController(
            rootView: MomentCallout(
                moment: moment, series: .temperature, sources: [.weather], conditions: [.temperature(.celsius)],
                formatter: formatter, isHeld: true, addMigraine: {}, addWords: "Add a migraine here", showsAll: .constant(false), clear: {}
            )
            .compact(true)
            .environment(\.dynamicTypeSize, .large)
        )
        let proposal = CGSize(width: 234, height: CGFloat.greatestFiniteMagnitude)

        let actual = pressure.sizeThatFits(in: proposal).height - temperature.sizeThatFits(in: proposal).height

        #expect(abs(actual - expectedDifference) < 0.5)
    }

    @Test func aConditionsHeldCalloutInTheForecastIsShorterThanAPressuresByTheChangeRowAlone() throws {
        let nine = Date(timeIntervalSince1970: 1_797_325_200)
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let weather = (0 ..< 6).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: nine.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 10, unit: .celsius))
            )
        }
        let forecast = (0 ..< 6).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_008, unit: .hectopascals),
                timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                source: .forecast,
                conditions: WeatherConditions(temperature: Measurement(value: 9, unit: .celsius))
            )
        }
        let entries = weather.map(PressureHistoryEntry.reading)
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let end = threePM.addingTimeInterval(6 * 3_600)
        let pressureLine = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)
        let temperatureLine = ConditionTimeline(entries: entries, condition: .temperature(.celsius))
        let moments = PressureMoments(
            timelines: [
                pressureLine,
                PressureTimeline(forecast: forecast, continuing: pressureLine, after: now, through: end, unit: .hectopascals)
            ],
            conditions: [
                temperatureLine,
                ConditionTimeline(forecast: forecast, continuing: temperatureLine, after: now, through: end)
            ],
            migraines: []
        )
        let moment = try #require(moments.moment(at: Date(timeIntervalSince1970: 1_797_354_000)))
        try #require(moment.isForecast)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let formatter = MomentFormatter(
            unit: .hectopascals,
            entries: [],
            locale: Locale(identifier: "en_US"),
            calendar: calendar,
            timeZone: calendar.timeZone,
            barometerIsOnThisDevice: true,
            deviceName: "iPhone",
            filter: .all,
            logHoldsOtherKinds: false
        )
        let expectedDifference: CGFloat = 44 + 4
        let pressure = UIHostingController(
            rootView: MomentCallout(
                moment: moment, series: .pressure, sources: [.weather], conditions: [.temperature(.celsius)],
                formatter: formatter, isHeld: true, addMigraine: nil, addWords: "Add a migraine here", showsAll: .constant(false), clear: {}
            )
            .compact(true)
            .environment(\.dynamicTypeSize, .large)
        )
        let temperature = UIHostingController(
            rootView: MomentCallout(
                moment: moment, series: .temperature, sources: [.weather], conditions: [.temperature(.celsius)],
                formatter: formatter, isHeld: true, addMigraine: nil, addWords: "Add a migraine here", showsAll: .constant(false), clear: {}
            )
            .compact(true)
            .environment(\.dynamicTypeSize, .large)
        )
        let proposal = CGSize(width: 234, height: CGFloat.greatestFiniteMagnitude)

        let actual = pressure.sizeThatFits(in: proposal).height - temperature.sizeThatFits(in: proposal).height

        #expect(abs(actual - expectedDifference) < 0.5)
    }
}
