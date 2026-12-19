import Foundation

/// Every record of the zone the keys are shared in.
package struct KeyRecords: Sendable, Equatable {
    /// Every device that published itself.
    package let devices: [DeviceRecord]
    /// Every envelope.
    package let wrappedKeys: [WrappedKeyRecord]

    /// The records given.
    package init(devices: [DeviceRecord], wrappedKeys: [WrappedKeyRecord]) {
        self.devices = devices
        self.wrappedKeys = wrappedKeys
    }
}
