import Afluent
import Clocks
import DependencyInjection
import Foundation
import Mockable
import os

/// The watch's asking for the pressure it shows, so opening the app brings the iPhone's newest report
/// rather than the one it last sent.
@Mockable
public protocol PressureReportRequester: Sendable {
    /// Asks the iPhone for its newest ``PressureReport`` and hands the answer to
    /// ``PressureReportReceiver``.
    ///
    /// It gives up after 15 seconds. When the iPhone is out of reach, doesn't answer in time or has no
    /// report, the watch keeps the report it held.
    ///
    /// Call it each time the app comes to the front.
    func request() async
}

struct _PressureReportRequester: PressureReportRequester {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReportRequester")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.pressureReportReceiver) private var receiver: PressureReportReceiver
    @ConstructorInjected(Container.watchTransferClock) private var clock: AnyClock<Duration>

    // The iPhone fills for up to 10 seconds before it answers (PressureReportResponder), and may have
    // to launch first.
    /// How long the watch waits for the answer.
    static let limit = Duration.seconds(15)

    func request() async {
        do {
            let answer = try await session.sendMessage(PressureReportRequest.message)
                .timeout(Self.limit, clock: clock)
                .execute()
            guard !answer.isEmpty else {
                Self.logger.debug("The iPhone had no report to answer with")
                return
            }
            receiver.receive(answer)
        } catch is CancellationError {
            Self.logger.debug("Asking the iPhone for a report was cancelled")
        } catch is Afluent.TimeoutError {
            // Out of reach for all that time, as a rule: an ordinary state, as below.
            Self.logger.debug("The iPhone didn't answer in time")
        } catch WatchSessionError.unreachable, WatchSessionError.unsupported {
            Self.logger.debug("No iPhone within reach to ask for a report")
        } catch let error as WatchSessionError {
            // Payload-free, so it names the failure alone. The watch goes on showing what it held.
            Self.logger.notice("Asking the iPhone for a report failed: \(String(describing: error), privacy: .public)")
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.notice("Asking the iPhone for a report failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension Container {
    // Unique: the requester holds nothing of its own; the session and the receiver it uses are cached.
    /// The watch's asking for the pressure it shows.
    public static let pressureReportRequester = Factory { _PressureReportRequester() as PressureReportRequester }
}
