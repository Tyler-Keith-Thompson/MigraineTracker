import SwiftUI

// In the environment rather than passed down: every panel and the readout name the barometer's
// source, several views deep, and the history screen sets it once at its root.
extension EnvironmentValues {
    /// Whether the barometer readings the history screen charts were taken on this device; false on
    /// one with no barometer, such as an iPad, whose barometer readings are synced from the person's
    /// iPhone, and which the screen's words then name as from it.
    @Entry var barometerIsOnThisDevice = true
}
