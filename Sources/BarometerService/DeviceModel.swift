import DependencyInjection
import Mockable

/// The device the app runs on, as far as its barometer goes: the seam over its model.
@Mockable
package protocol DeviceModel: Sendable {
    /// Whether the app runs as an iPad app: on an iPad, or as one on a Mac.
    ///
    /// The barometer service marks each reading with the ``DeviceFamily`` it was taken on, so the
    /// history keeps the iPhone's reading of a minute over an iPad's.
    var isIPad: Bool { get }
}

extension Container {
    // Named for the barometer, as the altimeter is, so it can't clash with another module's.
    // Unique: the conformer holds nothing, and reads the model each time it is asked.
    /// The device model the barometer service asks which family its readings are taken on.
    package static let barometerDeviceModel = Factory { _DeviceModel() as DeviceModel }
}
