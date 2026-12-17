import Foundation
import Testing

// Runs inside the watch app (the test's host), so passing means the app installed and launched.
@Suite
struct LaunchTests {
    @Test("The watch app launches in the watch simulator")
    func launches() {
        let expectedBundleIdentifier = "io.github.tyler-keith-thompson.migrainetracker.watchkitapp"

        let actual = Bundle.main.bundleIdentifier

        #expect(actual == expectedBundleIdentifier)
    }
}
