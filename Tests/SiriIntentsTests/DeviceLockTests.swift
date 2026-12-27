import Testing
@testable import SiriIntents

@Suite
struct DeviceLockTests {
    // The simulator has no passcode, so its protected data is always available. A Mac says nothing of
    // the lock, which counts as locked.
    @Test func aDeviceWithoutAPasscodeIsUnlockedAndOneThatCannotTellIsLocked() async {
        #if os(iOS)
            let expected = false
        #else
            let expected = true
        #endif

        let actual = await _DeviceLock().isLocked()

        #expect(actual == expected)
    }
}
