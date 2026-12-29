import AfluentTesting
import BarometerService
import CalloutPlacementModule
import ConcurrencyExtras
import Foundation
import MigraineLog
import OptionalFeatures
import PressureHistory
import PressureTimelineModule
import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// The charts' section showing all the weather, in a window of its own as wide as an iPhone's column between
// the margins, with a block where the screen puts TriggerPicker, whose heading is its first line, so the
// block's top is the heading's; each test waits until nothing has moved for a while. The weather reads
// an hour apart over the week before 3:00 PM UTC, Dec 15, 2026.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct AllWeatherCalloutTests {
    // Plots as wide as an iPhone SE's, a large iPhone's and an iPad's; 9.5 points is half a moment's dot
    // with its ring, and the 3 points its rule may stand before the moment.
    @Test("The callout never reaches the moment's rule or its dots, and a moment's keeps one width wherever it is", arguments: [250.0, 326, 1_130])
    func theCalloutStandsClearOfTheRule(plotWidth: Double) {
        let start = Date(timeIntervalSince1970: 1_797_346_800)
        let domain = start ... start.addingTimeInterval(1_000)
        let gap: CGFloat = 10
        var widths: Set<CGFloat> = []
        var clearances: [CGFloat] = []

        for second in 0 ... 1_000 {
            let plot = ChartPlot(
                frame: CGRect(x: 0, y: 0, width: plotWidth, height: 200), domain: domain, selected: start.addingTimeInterval(Double(second))
            )
            for room in [plot.roomBesideAnyRule, plot.roomBesideRule] {
                let placement = CalloutPlacement(selection: plot.selection, plot: 0 ... plotWidth, maxWidth: min(288, room - gap))
                let rule = CGFloat(second) / 1_000 * plotWidth
                clearances.append(max(placement.leadingEdge - rule, rule - placement.leadingEdge - placement.width))
                if room == plot.roomBesideAnyRule, second != 500 { widths.insert(placement.width) }
            }
        }

        #expect(widths.count == 1)
        #expect(clearances.allSatisfy { $0 >= 9.5 })
    }

    // The plot of an iPhone 390 points wide is 326 by 200, half of it less the gap 153. A line of the words is
    // about 18 points, and × 44 by 44.
    @Test(
        "At the default text size the callout holding a moment fits in the plot, is short where nothing started, and as short in the forecast",
        arguments: [(true, false, 153.0, 100.0 ... 190), (false, false, 153, 44 ... 60), (false, true, 153, 44 ... 60)]
    )
    func theMomentsCalloutIsShort(started: Bool, isForecast: Bool, expectedWidth: CGFloat, expectedHeights: ClosedRange<CGFloat>) throws {
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let reading = PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: threePM, source: .weather)
        let entries = started ? [MigraineEntry(start: threePM.addingTimeInterval(600), kind: .headache)] : []
        let past = PressureTimeline(entries: [.reading(reading)], source: .weather, unit: .hectopascals)
        let ahead = PressureTimeline(
            forecast: [PressureReading(pressure: reading.pressure, timestamp: threePM.addingTimeInterval(3_600), source: .forecast)],
            continuing: past, after: threePM, through: threePM.addingTimeInterval(7_200), unit: .hectopascals
        )
        let moments = PressureMoments(timelines: [past, ahead], conditions: [], migraines: entries.map(\.start))
        let moment = try #require(moments.moment(at: threePM.addingTimeInterval(isForecast ? 3_600 : 0)))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let formatter = MomentFormatter(
            unit: .hectopascals, entries: entries, locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: true
        )
        let sut = UIHostingController(
            rootView: MomentCallout(
                moment: moment, series: .allWeather, sources: [.weather], conditions: [], formatter: formatter, isHeld: true,
                addMigraine: {}, addWords: "Add a migraine here", showsAll: .constant(false), clear: {}
            )
            .environment(\.dynamicTypeSize, .large)
        )

        let actual = sut.sizeThatFits(in: CGSize(width: 153, height: 10_000))

        #expect(actual.width == expectedWidth)
        #expect(expectedHeights.contains(actual.height))
    }

    @Test("With a finger down there is a callout only where something started, or while the log can't say", arguments: [false, true])
    func aScrubbedMomentWithNothingStartedHasNoCallout(isHeld: Bool) throws {
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let reading = PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: threePM, source: .weather)
        let entry = MigraineEntry(start: threePM.addingTimeInterval(600))
        let timeline = PressureTimeline(entries: [.reading(reading)], source: .weather, unit: .hectopascals)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let logs: [[MigraineEntry]?] = [[entry], [], nil]
        var actual: [Bool] = []

        for entries in logs {
            let moments = PressureMoments(timelines: [timeline], conditions: [], migraines: (entries ?? []).map(\.start))
            let formatter = MomentFormatter(
                unit: .hectopascals, entries: entries, locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone,
                barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
            )
            for series in [HistorySeries.allWeather, .humidity] {
                let sut = MomentCallout(
                    moment: try #require(moments.moment(at: threePM)), series: series, sources: [.weather], conditions: [], formatter: formatter,
                    isHeld: isHeld, addMigraine: {}, addWords: "Add a migraine here", showsAll: .constant(false), clear: {}
                )
                actual.append(sut.isEmpty)
            }
        }

        #expect(actual == [false, false, !isHeld, false, false, false])
    }

    @Test(
        "The callout of a migraine added over the plot ends at or above the question under the key, whatever its words and the text size",
        arguments: [DynamicTypeSize.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge],
        ["Migraine added at 3:00 PM", "Migraine added at 3:00 PM on Dec 14", "Pain behind the left eye after flying added at 3:00 PM on Dec 14"]
    )
    func theCalloutEndsAtOrAboveTheQuestion(textSize: DynamicTypeSize, words: String) async throws {
        let end = Date(timeIntervalSince1970: 1_797_346_800)
        let readings = (0 ..< 168).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_013 + 9 * sin(Double(hour) / 18), unit: .hectopascals),
                timestamp: end.addingTimeInterval(Double(-hour) * 3_600),
                source: .weather
            )
        }
        let interval = DateInterval(start: end.addingTimeInterval(-7 * 86_400), end: end)
        let charts = await PressureCharts.charting(
            readings.map(PressureHistoryEntry.reading), over: .week, in: interval, unit: .inchesOfMercury, temperatureUnit: .fahrenheit
        )
        let selection = TimelineScrub().applying(.drag(end.addingTimeInterval(-86_400)), over: charts.moments(migraines: [])).applying(
            .lift, over: charts.moments(migraines: [])
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let callout = AddedMigraineCallout(
            words: words, nearby: "You logged one at 3:42 PM.", undo: {}, changeTime: {}, isBusy: false, changeFailure: nil, close: {}
        )
        let calloutBottom = LockIsolated<CGFloat?>(nil)
        let headingTop = LockIsolated<CGFloat?>(nil)
        let section = PressureChartsSection(
            pressure: .loaded(charts, selection), health: nil, entries: [], loggedStarts: [], filter: .all, logHoldsOtherKinds: false,
            showsMigraines: .constant(true), series: .constant(.allWeather), forwardSeries: .constant(nil), showsHealthLegend: .constant(false),
            showsHistograms: .constant(false), showsAllReadings: .constant(false), showsCallout: false, added: callout,
            scrub: { _ in }, selection: .constant(nil), addMigraine: nil,
            locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone, barometerIsOnThisDevice: true,
            deviceName: "iPhone", optionalFeatures: [.allWeatherChart],
            adding: {
                Color.clear
                    .frame(height: 300)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headingTop.setValue($0) }
            }
        )
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(textSize)
        window.frame = CGRect(x: 0, y: 0, width: 350, height: 1_500)
        window.rootViewController = UIHostingController(
            rootView: VStack { section; Spacer() }
                .backgroundPreferenceValue(AddedCalloutBoundsKey.self) { bounds in
                    GeometryReader { geometry in
                        let bottom = bounds.map { geometry[$0].maxY + geometry.frame(in: .global).minY }
                        Color.clear.onChange(of: bottom, initial: true) { calloutBottom.setValue(bottom) }
                    }
                }
                .dynamicTypeSize(textSize)
        )

        window.isHidden = false
        defer { window.isHidden = true }
        let settled = LockIsolated((places: [CGFloat?](), since: ContinuousClock.now))
        try await wait(
            until: settled.withValue { settled in
                let places = [calloutBottom.value, headingTop.value]
                if places != settled.places || places.contains(nil) { settled = (places, .now) }
                return settled.since.duration(to: .now) > .milliseconds(200)
            },
            timeout: .seconds(60)
        )
        let actual = try #require(calloutBottom.value)
        let expectedLimit = try #require(headingTop.value)

        #expect(actual <= expectedLimit)
    }

    @Test(
        "The callout of a moment moves nothing under the chart as it appears, changes sides and goes",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    func theMomentsCalloutMovesNothing(textSize: DynamicTypeSize) async throws {
        let end = Date(timeIntervalSince1970: 1_797_346_800)
        let readings = (0 ..< 168).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_013 + 9 * sin(Double(hour) / 18), unit: .hectopascals),
                timestamp: end.addingTimeInterval(Double(-hour) * 3_600),
                source: .weather
            )
        }
        let interval = DateInterval(start: end.addingTimeInterval(-7 * 86_400), end: end)
        let charts = await PressureCharts.charting(
            readings.map(PressureHistoryEntry.reading), over: .week, in: interval, unit: .inchesOfMercury, temperatureUnit: .fahrenheit
        )
        let moments = charts.moments(migraines: [])
        let late = TimelineScrub().applying(.drag(end.addingTimeInterval(-86_400)), over: moments)
        let early = late.applying(.drag(end.addingTimeInterval(-6 * 86_400)), over: moments)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let add = MomentAdder(
            start: \.interval.start, add: { _ in },
            dates: EntryDateStyles(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
        )
        var headingTops: [CGFloat] = []

        for selection in [TimelineScrub(), late, late.applying(.lift, over: moments), early, early.applying(.lift, over: moments)] {
            let headingTop = LockIsolated<CGFloat?>(nil)
            let section = PressureChartsSection(
                pressure: .loaded(charts, selection), health: nil, entries: [], loggedStarts: [], filter: .all, logHoldsOtherKinds: false,
                showsMigraines: .constant(true), series: .constant(.allWeather), forwardSeries: .constant(nil), showsHealthLegend: .constant(false),
                showsHistograms: .constant(false), showsAllReadings: .constant(false), showsCallout: true, added: nil,
                scrub: { _ in }, selection: .constant(nil), addMigraine: add,
                locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone, barometerIsOnThisDevice: true,
                deviceName: "iPhone", optionalFeatures: [.allWeatherChart],
                adding: {
                    Color.clear
                        .frame(height: 300)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headingTop.setValue($0) }
                }
            )
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(textSize)
            window.frame = CGRect(x: 0, y: 0, width: 350, height: 4_000)
            window.rootViewController = UIHostingController(rootView: VStack { section; Spacer() }.dynamicTypeSize(textSize))
            window.isHidden = false
            defer { window.isHidden = true }
            let settled = LockIsolated((place: CGFloat?.none, since: ContinuousClock.now))
            try await wait(
                until: settled.withValue { settled in
                    let place = headingTop.value
                    if place != settled.place || place == nil { settled = (place, .now) }
                    return settled.since.duration(to: .now) > .milliseconds(200)
                },
                timeout: .seconds(60)
            )
            headingTops.append(try #require(headingTop.value))
        }

        #expect(Set(headingTops).count == 1)
    }
}
