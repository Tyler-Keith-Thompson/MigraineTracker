import Afluent
import DependencyInjection
import Foundation
import Testing
import WatchTransfer

// The Data Protection class of the identifiers' file. macOS keeps and reports the class as iOS does.
// Left out of the simulators' runs: a simulator reports no protection class for any file, so only the
// Mac, and a device, can show the one the store sets.
#if !targetEnvironment(simulator)
@Suite(.timeLimit(.minutes(1)))
struct ReceivedMigraineIDsFileProtectionTests {
    @Test func theFileIsProtectedUntilTheFirstUnlock() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
        let url = directory.appending(path: "ReceivedMigraineIDs")
        let expected = FileProtectionType.completeUntilFirstUserAuthentication
        defer { try? FileManager.default.removeItem(at: directory) }
        // Another class for the directory, so the file can't take the expected one from it.
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )
        try await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()

            try await Container.receivedMigraineIDsFile(url).insert(UUID()).execute()
            let actual = try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType

            #expect(actual == expected)
        }
    }
}
#endif
