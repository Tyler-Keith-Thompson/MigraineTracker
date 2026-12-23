@testable import RemoteLogging
import Testing

@Suite struct RemoteLogContextTests {
    @Test(arguments: [
        ("iPhone17,3", "iPhone"),
        ("iPad16,3", "iPad"),
        ("Watch7,1", "Apple Watch"),
        ("Mac16,10", "Mac"),
        ("arm64", "Mac"),
        ("x86_64", "Mac"),
        ("AppleTV14,1", "Other"),
        ("", "Other")
    ])
    func theFamilyIsReadFromTheModelIdentifiersPrefix(machine: String, expected: String) {
        let actual = RemoteLogContext.deviceFamily(machine: machine)

        #expect(actual == expected)
    }

    @Test func theRunningContextNamesTheSystemAndAFamilyButNoModel() {
        let sut = RemoteLogContext.current

        #expect(sut.osVersion.hasPrefix("macOS "))
        #expect(sut.deviceFamily == "Mac")
        #expect(!sut.appVersion.isEmpty)
    }
}
