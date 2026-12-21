import DependencyInjection
import Mockable

/// The device the app runs on, as far as its barometer goes: the seam over its model.
@Mockable
package protocol DeviceModel: Sendable {
    /// Whether the app runs as an iPad app: on an iPad, or as one on a Mac.
    ///
    /// The pressure history keeps one barometer series, the iPhone's, which the watch's readings
    /// join and the person's other devices sync. An iPad's barometer would read another place, so
    /// the barometer service treats an iPad as having none, whether or not its hardware has one.
    var isIPad: Bool { get }
}

extension Container {
    // Named for the barometer, as the altimeter is, so it can't clash with another module's.
    // Unique: the conformer holds nothing, and reads the model each time it is asked.
    /// The device model the barometer service asks whether this is an iPad.
    package static let barometerDeviceModel = Factory { _DeviceModel() as DeviceModel }
}
