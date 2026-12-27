import Afluent
import Clocks
import Foundation
import HealthService
import HealthTimelineModule
import os
import PressureTimelineModule
import SwiftUI

/// The nights of sleep and days of heart rate variability shown under the weather on the chart of all
/// the weather, and the period they were read for. Kept nowhere but in the screen's state.
struct HistoryHealth: Equatable {
    /// The period they were read for.
    let period: HistoryPeriod
    /// The nights and days.
    let timeline: HealthTimeline

    // The one category RemoteLogging never sends: a line here can say that the person shares Health
    // data. No stage is timed either, as the forecasts' are, since a span of this read would say so too.
    private static let onDeviceLogger = Logger(subsystem: "HistoryFeature", category: "OnDevice")

    /// What `request` asks for, through `service`, or `nil` when it can't be read, the read is
    /// cancelled, or it doesn't answer within ``HistoryForecast/timeout`` on `clock`. A kind refused, or
    /// one that fails alone, has no marks.
    @concurrent
    static func reading(_ request: Request, service: HealthService, clock: AnyClock<Duration>) async -> HistoryHealth? {
        do {
            // Built for this call, so the timeout cancels this read alone.
            let samples = try await service
                .healthSamples(
                    of: [.sleep, .heartRateVariability],
                    in: HealthTimeline.readingInterval(for: request.span, calendar: request.calendar)
                )
                .timeout(HistoryForecast.timeout, clock: clock)
                .execute()
            return HistoryHealth(
                period: request.period,
                timeline: HealthTimeline(samples, over: request.span, calendar: request.calendar)
            )
        } catch _ where Task.isCancelled {
            // The screen went away or shows something else.
            onDeviceLogger.debug("HistoryHealth: the read was cancelled")
        } catch is CancellationError {
            onDeviceLogger.debug("HistoryHealth: the read was cancelled")
        } catch is TimeoutError {
            onDeviceLogger.notice("HistoryHealth: no answer in time, so the weather shows alone")
        } catch let error as HealthServiceError {
            // Payload-free, so it names the failure and carries nothing of the person's.
            onDeviceLogger.notice("HistoryHealth: the read failed, so the weather shows alone: \(String(describing: error), privacy: .public)")
        } catch {
            // The service throws nothing else, but an error of unknown shape could carry a value.
            onDeviceLogger.notice("HistoryHealth: the read failed, so the weather shows alone: \(String(describing: error), privacy: .private)")
        }
        return nil
    }

    /// What to read: a change of any of it reads again.
    struct Request: Equatable {
        /// The period the charts cover.
        let period: HistoryPeriod
        /// The times the bands span, up to now.
        let span: DateInterval
        /// The person's calendar, in their time zone.
        let calendar: Calendar
    }
}

extension HistoryHealth.Request {
    /// The read for `charts`, in `calendar` with `timeZone`, the earliest of `starts` being when the
    /// first entry started; `nil` over the whole history while it holds no weather and no entry, when
    /// there is nothing to bound the read by.
    init?(charts: PressureCharts, starts: [Date], calendar: Calendar, timeZone: TimeZone) {
        let bounds = switch charts.period {
        case .day, .week, .month: [charts.interval.start]
        case .all: starts.filter { charts.interval.contains($0) }
        }
        guard let start = (bounds + charts.firstPoints).min(), start < charts.interval.end else { return nil }
        var calendar = calendar
        calendar.timeZone = timeZone
        self.init(period: charts.period, span: DateInterval(start: start, end: charts.interval.end), calendar: calendar)
    }
}

extension PressureCharts {
    /// When each of the weather's lines starts, for those with a point.
    fileprivate var firstPoints: [Date] {
        [weatherTimeline.segments.first?.points.first?.time].compactMap(\.self)
            + conditionTimelines.compactMap { $0.segments.first?.points.first?.time }
    }
}

extension HistoryView.PressureState {
    /// The Health read for the charts showing, or `nil` while none are or `series` isn't all the
    /// weather's.
    func healthRequest(for series: HistorySeries, starts: [Date]?, calendar: Calendar, timeZone: TimeZone) -> HistoryHealth.Request? {
        guard case .loaded(let charts, _) = self, series == .allWeather else { return nil }
        return HistoryHealth.Request(charts: charts, starts: starts ?? [], calendar: calendar, timeZone: timeZone)
    }
}

extension View {
    // Keyed by the request, so it runs beside the forecast once the charts show, and again when the
    // screen appears or other charts show. A read that failed shows none rather than the one before it,
    // which the person may have turned off since.
    /// Reads what `request` asks for into `health` each time it changes or this view appears, through
    /// `service` within a time on `clock`; nothing while it is `nil`.
    func readingHealth(
        _ request: HistoryHealth.Request?,
        into health: Binding<HistoryHealth?>,
        service: HealthService,
        clock: AnyClock<Duration>
    ) -> some View {
        task(id: request) {
            guard let request else { return }
            let read = await HistoryHealth.reading(request, service: service, clock: clock)
            guard !Task.isCancelled else { return }
            health.wrappedValue = read
        }
    }
}
