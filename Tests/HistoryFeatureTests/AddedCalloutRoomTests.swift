import AfluentTesting
import BarometerService
import ConcurrencyExtras
import Foundation
import MigraineLog
import PressureHistory
import PressureTimelineModule
import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// The charts' section in a window of its own, as wide as an iPhone's column between the margins, with a
// block where the screen puts TriggerPicker, whose heading is its first line, so the block's top is the
// heading's. The callout is laid out by Swift Charts' plot, which only a window draws, so the test waits
// until it has a place and neither it nor the block has moved for a while; the callout's bounds are the ones the section
// itself reads. The weather reads an hour apart over the week before 3:00 PM UTC, Dec 15, 2026.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct AddedCalloutRoomTests {
    @Test(
        "The callout of a migraine added ends at or above the heading under the chart, whatever its words and the text size",
        arguments: [DynamicTypeSize.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge],
        ["Migraine added at 3:00 PM", "Migraine added at 3:00 PM on Dec 14", "Pain behind the left eye after flying added at 3:00 PM on Dec 14"]
    )
    func theCalloutEndsAtOrAboveTheHeading(textSize: DynamicTypeSize, words: String) async throws {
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
            showsMigraines: .constant(true), series: .constant(.pressure), forwardSeries: .constant(nil), showsHealthLegend: .constant(false),
            showsHistograms: .constant(false), showsAllReadings: .constant(false), showsCallout: false, added: callout,
            scrub: { _ in }, selection: .constant(nil), addMigraine: nil,
            locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone, barometerIsOnThisDevice: true,
            deviceName: "iPhone", optionalFeatures: [],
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

    @Test("The callout of a moment selected moves nothing under the chart, however far past it the callout reaches")
    func theMomentsCalloutMovesNothing() async throws {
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
        let held = TimelineScrub().applying(.drag(end.addingTimeInterval(-86_400)), over: moments).applying(.lift, over: moments)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        var headingTops: [CGFloat] = []

        // With "All readings" open, which makes the callout its tallest.
        for selection in [TimelineScrub(), held] {
            let headingTop = LockIsolated<CGFloat?>(nil)
            let section = PressureChartsSection(
                pressure: .loaded(charts, selection), health: nil, entries: [], loggedStarts: [], filter: .all, logHoldsOtherKinds: false,
                showsMigraines: .constant(true), series: .constant(.pressure), forwardSeries: .constant(nil), showsHealthLegend: .constant(false),
                showsHistograms: .constant(false), showsAllReadings: .constant(true), showsCallout: true, added: nil,
                scrub: { _ in }, selection: .constant(nil), addMigraine: nil,
                locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone, barometerIsOnThisDevice: true,
                deviceName: "iPhone", optionalFeatures: [],
                adding: {
                    Color.clear
                        .frame(height: 300)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headingTop.setValue($0) }
                }
            )
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = .large
            window.frame = CGRect(x: 0, y: 0, width: 350, height: 1_500)
            window.rootViewController = UIHostingController(rootView: VStack { section; Spacer() }.dynamicTypeSize(.large))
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

        #expect(headingTops[0] == headingTops[1])
    }
}
