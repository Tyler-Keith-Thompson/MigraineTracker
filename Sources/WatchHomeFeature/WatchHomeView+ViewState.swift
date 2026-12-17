import BarometerService
import Foundation
import WatchTransfer

extension WatchHomeView {
    /// What the screen shows of the pressure: a case for each thing it can show.
    enum ViewState: Equatable {
        /// Neither a report from the iPhone nor a reading of the watch's barometer yet.
        case waiting
        /// The watch barometer's newest reading, before any report from the iPhone.
        case barometer(PressureReading)
        /// The iPhone's newest report, with the watch barometer's newest reading when there is one,
        /// as it reads at `now`.
        case report(PressureReport, barometer: PressureReading?, now: Date)
    }
}
