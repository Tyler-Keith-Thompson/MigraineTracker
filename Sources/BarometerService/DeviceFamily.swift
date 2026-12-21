// Named for Apple's device families (UIDeviceFamily, TARGETED_DEVICE_FAMILY: iPhone, iPad), which
// sort hardware the way the history needs: by the kind of device a reading came from, not by the
// screen's idiom, which says phone for an iPhone app on an iPad. The watch has a family of its own
// there, but its readings join the iPhone's series (the watch records only for the iPhone it is
// paired with, and the iPhone keeps them), so they carry the iPhone's.
/// The kind of device a barometer reading was taken on, which decides whose reading the history
/// keeps when two devices recorded the same minute.
public enum DeviceFamily: String, Sendable, Hashable, Codable, CaseIterable {
    /// An iPhone, or the Apple Watch paired with it: the history's own barometer series, kept over
    /// an iPad's reading of the same minute.
    case iPhone
    /// An iPad, whose reading stands where the iPhone recorded none.
    case iPad
}
