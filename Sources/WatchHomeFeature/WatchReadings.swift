import BarometerService
import Foundation
import MigraineLog
import WatchTransfer

/// The pressure as the watch's screen shows it: the iPhone's newest report and the watch barometer's
/// newest reading, with every barometer reading handed to the recorder, which sends the first of each
/// minute to the iPhone.
struct WatchReadings {
    /// The watch barometer's readings.
    let readings: PressureReadings
    /// The iPhone's reports, the newest first.
    let reports: AsyncStream<PressureReport>
    /// What sends the barometer's readings to the iPhone.
    let recorder: BarometerRecorder
    /// The time a report's age is measured at.
    let clock: WallClock

    /// What reaches the loop in ``run(isolation:show:)``.
    private enum Event: Sendable {
        case reading(PressureReading)
        case report(PressureReport)
    }

    // The barometer and the reports come to one loop as events, which folds them in the order they
    // come. The barometer's readings also go to the recorder, from the task that reads them, which
    // ends the recorder's readings as it ends, cancelled with the screen or because the barometer
    // stopped; the recorder then sends what it gathered, in tasks of its own that outlive the
    // screen's. The barometer may end with an error (no barometer, or motion access off), and the
    // reports go on: the screen keeps the last reading it showed.
    /// Reads the barometer and the reports until the task is cancelled, calling `show` with the
    /// state each one puts the screen in.
    ///
    /// - Parameters:
    ///   - isolation: The actor `show` is called on.
    ///   - show: Called with each state, in order.
    func run(isolation: isolated (any Actor)? = #isolation, show: (WatchHomeView.ViewState) -> Void) async {
        let readings = readings
        let reports = reports
        let recorder = recorder
        let (events, event) = AsyncStream.makeStream(of: Event.self)
        let (recorded, record) = AsyncStream.makeStream(of: PressureReading.self)
        await withDiscardingTaskGroup { group in
            // Under SE-0420 a closure takes an isolated parameter's actor only when it captures it, so
            // without this line the body, and `show` with it, runs nonisolated, and the screen's state
            // changes off the main actor.
            isolation?.assertIsolated()
            group.addTask { await recorder.record(recorded) }
            group.addTask {
                do throws(BarometerError) {
                    for try await reading in readings {
                        record.yield(reading)
                        event.yield(.reading(reading))
                    }
                } catch {
                    // Nothing to show for it: the screen keeps the last reading, or the report alone.
                }
                record.finish()
            }
            group.addTask {
                for await report in reports {
                    event.yield(.report(report))
                }
            }
            var report: PressureReport?
            var barometer: PressureReading?
            for await next in events {
                switch next {
                case .reading(let reading): barometer = reading
                case .report(let newest): report = newest
                }
                show(Self.state(report: report, barometer: barometer, now: clock.now))
            }
        }
    }

    /// The state `report` and `barometer` put the screen in at `now`.
    private static func state(report: PressureReport?, barometer: PressureReading?, now: Date) -> WatchHomeView.ViewState {
        if let report {
            return .report(report, barometer: barometer, now: now)
        }
        return barometer.map(WatchHomeView.ViewState.barometer) ?? .waiting
    }
}
