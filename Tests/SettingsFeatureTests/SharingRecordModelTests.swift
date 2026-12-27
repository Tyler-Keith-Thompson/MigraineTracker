import DependencyInjection
import Testing
@testable import SettingsFeature

@MainActor
@Suite struct SharingRecordModelTests {
    @Test func leavingTheRecordsPageLetsGoOfAFailedDeletion() {
        withTestContainer {
            let sut = SharingRecordModel()
            sut.showsRecord = true
            sut.deletion = .failed

            sut.showsRecord = false

            #expect(sut.deletion == .idle)
        }
    }

    // It failed once they had left, so nothing has said so yet.
    @Test func comingBackToTheRecordsPageKeepsADeletionThatFailedMeanwhile() {
        withTestContainer {
            let sut = SharingRecordModel()
            sut.showsRecord = false
            sut.deletion = .failed

            sut.showsRecord = true

            #expect(sut.deletion == .failed)
        }
    }

    @Test func leavingTheRecordsPageKeepsADeletionThatIsStillRunning() {
        withTestContainer {
            let sut = SharingRecordModel()
            sut.showsRecord = true
            sut.deletion = .deleting

            sut.showsRecord = false

            #expect(sut.deletion == .deleting)
        }
    }
}
