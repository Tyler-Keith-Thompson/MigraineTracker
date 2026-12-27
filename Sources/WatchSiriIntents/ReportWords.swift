/// What Siri says when there is no report from the iPhone to answer from.
enum ReportWords {
    /// The report the watch keeps can't be read.
    static let unreadable = "Headfront can't read what your iPhone sent right now. If your watch has just restarted, unlock it once and ask again."
    /// The iPhone has sent none yet.
    static let missing = "Your iPhone hasn't sent the weather to your watch yet. Open Headfront on your iPhone, then ask again."
}
