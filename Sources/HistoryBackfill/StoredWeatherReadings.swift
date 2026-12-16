import Afluent
import BarometerService
import DependencyInjection

// A subject rather than a re-read of the history on a timer: a screen that shows the weather series
// learns of each fill the moment it is stored, and decrypts nothing more than it read when it
// appeared. Subscribers get only what is sent after they subscribe, so a screen subscribes before it
// reads the history, and a fill that lands in between reaches it both ways; readings of the same
// hour count as one.
/// The weather readings each fill stores, as it stores them, for the screens that show them.
public struct StoredWeatherReadings: Sendable {
    private let subject = PassthroughSubject<[PressureReading]>()

    /// A feed no one has sent to yet.
    public init() { }

    /// A subscription to the readings stored from now on: one array per fill that stored any,
    /// buffered until read.
    ///
    /// Cancelling a task waiting in its `next()` ends it; subscribe again for more.
    public func subscription() -> SubjectSubscription<[PressureReading]> {
        subject.makeSubscription()
    }

    /// Tells every subscriber that `readings` were stored.
    ///
    /// - Parameter readings: The readings a fill stored; none sends nothing.
    package func send(_ readings: [PressureReading]) {
        guard !readings.isEmpty else { return }
        subject.send(readings)
    }
}

extension Container {
    // Cached: the fill sends and the screens subscribe through the one feed.
    /// The feed the weather fill tells of the readings it stores; tests resolve it with
    /// `useProduction()`.
    public static let storedWeatherReadings = Factory(scope: .cached) { StoredWeatherReadings() }
}
