import Foundation
import HealthService
import HealthTimelineModule
import PressureUnits
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature
@testable import PressureTimelineModule

// What is usual on the chart of all the weather: its words, its line and where it stands, without a screen.
// Midnight is the start of Saturday, December 19, 2026, in UTC, and now is 3:00 PM that day.
@Suite
struct HealthSeriesUsualTests {
    // Nights of 7 and a half hours and days of 50 ms for ten days, then one of `hours` and ten times as many
    // milliseconds.
    @Test(arguments: [
        (
            4.5, "well below your usual of 7 hours 30 minutes", "well below your usual of 75 milliseconds",
            " 1 night well below your usual.", " 1 day well below your usual."
        ),
        (6.5, "below your usual of 7 hours 30 minutes", "below your usual of 75 milliseconds", "", ""),
        (7.5, "the same as your usual", "the same as your usual", "", ""),
        (9, "above your usual of 7 hours 30 minutes", "above your usual of 75 milliseconds", "", "")
    ])
    func voiceOverComparesAMarkWithTheUsual(hours: Double, sleep: String, heart: String, sleepCount: String, heartCount: String) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = (0 ... 10).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            let asleep = day == 0 ? hours : 7.5
            return HealthSample(start: start, end: start.addingTimeInterval(asleep * 3_600), value: asleep * 10)
        }
        let samples = HealthSamples([.sleep: recorded, .heartRateVariability: recorded])
        let series = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar)).series(over: .week)
        let moment = PressureMoment(
            interval: DateInterval(start: midnight.addingTimeInterval(9 * 3_600), duration: 3_600),
            readings: [], conditions: [], migraines: [], isGapEdge: false
        )
        let locale = Locale(identifier: "en_US")
        let night = HealthSeries.Quantity.sleep.spoken(hours, locale: locale)
        let day = HealthSeries.Quantity.heartRateVariability.spoken(hours * 10, locale: locale)

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: locale, calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        #expect(series.map { sut.spoken($0, at: moment) } == [
            "Sleep \(night), night to December 19, \(sleep).", "Heart rate variability \(day), December 19, \(heart)."
        ])
        #expect(sut.summary(of: series[0]).hasPrefix("Latest \(night), night to December 19, \(sleep). "))
        #expect(sut.summary(of: series[0]).hasSuffix("minutes." + sleepCount) || sut.summary(of: series[0]).hasSuffix("hours." + sleepCount))
        #expect(sut.summary(of: series[1]).hasSuffix("milliseconds." + heartCount))
        #expect(series.map { sut.usual(of: $0, at: moment) } == [.value("usual 7\u{00A0}h 30\u{00A0}min"), .value("usual 75")])
    }

    // Nothing on the 17th, whose noon is more than a day after the night before it.
    @Test func aMomentWithNothingRecordedKeepsTheUsualsLineEmpty() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = (0 ... 12).filter { $0 != 2 }.map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(7 * 3_600), value: 50)
        }
        let samples = HealthSamples([.sleep: recorded, .heartRateVariability: recorded])
        let series = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar)).series(over: .week)
        let moment = PressureMoment(
            interval: DateInterval(start: midnight.addingTimeInterval(-1.5 * 86_400), duration: 3_600),
            readings: [], conditions: [], migraines: [], isGapEdge: false
        )

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        #expect(series.map { sut.value(of: $0, at: moment) } == ["No reading", "No reading"])
        #expect(series.map { sut.usual(of: $0, at: moment) } == [.blank, .blank])
    }

    // Six days: a short night among them stands out from nothing.
    @Test func withTooFewDaysThereIsTheValueAloneAndNoLine() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = (0 ... 5).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval((day == 0 ? 3 : 8) * 3_600), value: day == 0 ? 20 : 50)
        }
        let samples = HealthSamples([.sleep: recorded, .heartRateVariability: recorded])
        let series = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar)).series(over: .week)

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        #expect(series.count == 2)
        #expect(series.map { sut.usual(of: $0, at: nil) } == [.none, .none])
        #expect(series.allSatisfy { $0.usualLine(within: span.start ... span.end).isEmpty })
        #expect(series.allSatisfy { $0.bars(within: span.start ... span.end).allSatisfy { !$0.isWellBelowUsual } })
        #expect(series.map(\.scale) == series.map(\.extremes))
        #expect(sut.summary(of: series[0]) == "Latest 3 hours, night to December 19. From 3 hours to 8 hours.")
    }

    // A usual of 8 hours and 50 ms from the 18th on, the eighth day: the line runs from the start of that day
    // through each one's middle to now, 3:00 PM on the 19th, and only the short night and low day of the 19th
    // are marked.
    @Test func theUsualsLineRunsThroughTheDaysThatHaveOneUpToNow() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = midnight.addingTimeInterval(15 * 3_600)
        let span = DateInterval(start: midnight.addingTimeInterval(-10 * 86_400), end: now)
        let recorded = (0 ... 8).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval((day == 0 ? 4 : 8) * 3_600), value: day == 0 ? 30 : 50)
        }
        let timeline = HealthTimeline(HealthSamples([.sleep: recorded, .heartRateVariability: recorded]), over: span, calendar: calendar)
        let times = [midnight.addingTimeInterval(-86_400), midnight.addingTimeInterval(-43_200), midnight.addingTimeInterval(7.5 * 3_600), now]

        let sleep = HealthSeries(quantity: .sleep, timeline: timeline)
        let heart = HealthSeries(quantity: .heartRateVariability, timeline: timeline)
        // Three days of forecast after now, where no line is drawn.
        let domain = span.start ... now.addingTimeInterval(3 * 86_400)

        #expect(sleep.usualLine(within: domain) == [times.map { TimelinePoint(time: $0, value: 8) }])
        #expect(heart.usualLine(within: domain) == [times.map { TimelinePoint(time: $0, value: 50) }])
        #expect(sleep.bars(within: domain).map(\.isWellBelowUsual) == Array(repeating: false, count: 8) + [true])
        #expect(heart.bars(within: domain).map(\.isWellBelowUsual) == Array(repeating: false, count: 8) + [true])
    }

    // Nights of 5 hours after a usual 8, and of 10: the plot reaches the higher of the usual and the longest.
    // The variability's reaches from a fifth under its usual 50 to a fifth over, or to a value past that.
    @Test(arguments: [(5.0, 48.0, 8.0, 40.0 ... 60.0), (10, 30, 10, 30 ... 60), (8, 70, 8, 40 ... 70)])
    func thePlotHoldsTheUsual(hours: Double, milliseconds: Double, expectedSleep: Double, expectedHeart: ClosedRange<Double>) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight, end: midnight.addingTimeInterval(15 * 3_600))
        func recorded(_ latest: Double, usual: Double, hours: Bool) -> [HealthSample] {
            (0 ... 9).map { day in
                let start = midnight.addingTimeInterval(Double(-day) * 86_400)
                let value = day == 0 ? latest : usual
                return HealthSample(start: start, end: start.addingTimeInterval(hours ? value * 3_600 : 0), value: value)
            }
        }
        let samples = HealthSamples([
            .sleep: recorded(hours, usual: 8, hours: true), .heartRateVariability: recorded(milliseconds, usual: 50, hours: false)
        ])
        let health = HistoryHealth(period: .day, timeline: HealthTimeline(samples, over: span, calendar: calendar)).series(over: .day)
        let heart = OverlaidSeries.health(.heartRateVariability)

        let sut = OverlaidPlot(weather: [], health: health, domain: span.start ... span.end)
        let heights = sut.span(of: heart)
        let share = (milliseconds - expectedHeart.lowerBound) / (expectedHeart.upperBound - expectedHeart.lowerBound)
        let expectedHeight = heights.lowerBound + share * (heights.upperBound - heights.lowerBound)

        #expect(sut.scale(of: .health(.sleep)) == 0 ... expectedSleep)
        #expect(sut.scale(of: heart) == expectedHeart)
        // The figures brought forward are the real low and high, at their own heights.
        #expect(sut.extremes(of: heart) == milliseconds ... milliseconds)
        #expect(abs(sut.figureHeights(of: heart).lowerBound - expectedHeight) < 0.0001)
        #expect(abs(sut.figureHeights(of: heart).upperBound - expectedHeight) < 0.0001)
    }

    // Two weeks of 8 hours and then one of 4, over a hundred days, each night's length its value.
    @Test func aLowWeekIsSaidToBeAWeek() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        calendar.firstWeekday = 1
        let span = DateInterval(start: midnight.addingTimeInterval(-100 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let nights = (0 ... 20).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval((day < 7 ? 4 : 8) * 3_600), value: 1)
        }
        let timeline = HealthTimeline(HealthSamples([.sleep: nights]), over: span, calendar: calendar)

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        #expect(sut.summary(of: HealthSeries(quantity: .sleep, timeline: timeline))
            == "Latest 4 hours, average a night, December 13\u{2009}–\u{2009}19, 2026, well below your usual of 8 hours. "
            + "From 4 hours to 8 hours. 1 week well below your usual.")
    }

    // The graph says each night with how it compares.
    @Test func theAudioGraphSaysHowEachNightCompares() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let locale = Locale(identifier: "en_US")
        let span = DateInterval(start: midnight.addingTimeInterval(-7 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let nights = (0 ... 7).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval((day == 0 ? 4 : 8) * 3_600), value: 1)
        }
        let health = HistoryHealth(period: .week, timeline: HealthTimeline(HealthSamples([.sleep: nights]), over: span, calendar: calendar))
        let formatter = MomentFormatter(
            unit: .hectopascals, entries: [], locale: locale, calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        let sut = AllWeatherAudioGraph(
            plot: OverlaidPlot(weather: [], health: health.series(over: .week), domain: span.start ... span.end),
            period: .week, timeStyle: Date.FormatStyle(locale: locale, timeZone: utc), formatter: formatter
        )

        #expect(sut.graph.series.map(\.name) == ["Sleep"])
        #expect(sut.graph.series.first?.points.suffix(2).map(\.spoken) == ["8 hours", "4 hours, well below your usual of 8 hours"])
        #expect(sut.graph.series.first?.points.last?.time == midnight)
    }
}
