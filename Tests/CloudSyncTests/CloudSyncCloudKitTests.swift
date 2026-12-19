import CloudKit
import CloudSync
import Foundation
import Testing

// What the CloudKit adapter decides itself: how a CKError reads, and how a record is laid out in a
// CKRecord and read back. No test reaches iCloud: CloudKit refuses a process without the app's
// iCloud entitlement.
@Suite
struct CloudSyncCloudKitTests {
    @Test(arguments: [
        (CKError.Code.networkUnavailable, RecordSyncError.networkFailure),
        (.networkFailure, .networkFailure),
        (.serviceUnavailable, .networkFailure),
        (.requestRateLimited, .networkFailure),
        (.zoneBusy, .networkFailure),
        (.quotaExceeded, .quotaExceeded),
        (.notAuthenticated, .notAuthenticated),
        (.accountTemporarilyUnavailable, .accountTemporarilyUnavailable),
        (.operationCancelled, .cancelled),
        (.internalError, .failure),
        (.zoneNotFound, .failure),
        (.batchRequestFailed, .failure)
    ])
    func aCloudKitErrorMeansWhatItsCodeSays(code: CKError.Code, expected: RecordSyncError) {
        let actual = RecordSyncError(CKError(code))

        #expect(actual == expected)
    }

    @Test func aPartialFailureMeansWhatItsFirstItemThatFailedForItsOwnReasonSays() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let failure = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [
                CKRecord.ID(recordName: "a", zoneID: zone): CKError(.batchRequestFailed),
                CKRecord.ID(recordName: "b", zoneID: zone): CKError(.quotaExceeded)
            ]
        ])
        let expected = RecordSyncError.quotaExceeded

        let actual = RecordSyncError(failure)

        #expect(actual == expected)
    }

    // In the order given, as a partial failure's items come in no order of their own: an item
    // that failed only because another did says nothing of why.
    @Test func theMostTellingErrorPassesOverThoseThatFailedForAnother() {
        let errors: [any Error] = [CKError(.batchRequestFailed), CKError(.quotaExceeded), CKError(.networkFailure)]
        let expected = RecordSyncError.quotaExceeded

        let actual = RecordSyncError.mostTelling(errors)

        #expect(actual == expected)
    }

    @Test func aPartialFailureWhoseItemsAllFailedForAnotherSaysFailure() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let failure = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [CKRecord.ID(recordName: "a", zoneID: zone): CKError(.batchRequestFailed)]
        ])
        let expected = RecordSyncError.failure

        let actual = RecordSyncError(failure)

        #expect(actual == expected)
    }

    @Test func aPartialFailureWithNoItemsSaysFailure() {
        let expected = RecordSyncError.failure

        let actual = RecordSyncError(CKError(.partialFailure))

        #expect(actual == expected)
    }

    @Test func noErrorsHaveNoMostTellingOne() {
        let actual = RecordSyncError.mostTelling([])

        #expect(actual == nil)
    }

    @Test func aCancellationErrorMeansCancelledAndARecordSyncErrorMeansItself() {
        let expected: [RecordSyncError] = [.cancelled, .accountChanged, .failure]

        let actual = [
            RecordSyncError(CancellationError()),
            RecordSyncError(RecordSyncError.accountChanged),
            RecordSyncError(URLError(.notConnectedToInternet))
        ]

        #expect(actual == expected)
    }

    // Every field a record holds in iCloud is the same for each kind: there is no kind among them.
    @Test func aRecordHoldsOnlyItsLayoutKeyIdentifierAndPayload() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let expected = ["keyIdentifier", "layout", "payload"]

        let actual = CloudRecord(name: "name", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))
            .record(in: zone, systemFields: nil)
            .allKeys()
            .sorted()

        #expect(actual == expected)
    }

    @Test func aRecordReadsBackAsItWasLaidOutInItsZone() throws {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let expected = CloudRecord(name: "name", layout: 1, keyIdentifier: Data([1, 2]), payload: Data([3, 4, 5]))

        let record = expected.record(in: zone, systemFields: nil)
        let actual = CloudRecord(record)

        #expect(actual == expected)
        #expect(record.recordType == CloudRecord.recordType)
        #expect(record.recordID == CKRecord.ID(recordName: "name", zoneID: zone))
    }

    // The system fields of the version iCloud holds carry its change tag, so a record that carries
    // them goes in that version's place.
    @Test func aRecordMadeWithTheSystemFieldsOfAVersionICloudHoldsIsThatRecord() throws {
        // iCloud's version names its zone's owner, which a record made anew leaves as the current user.
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let heldZone = CKRecordZone.ID(zoneName: "Records", ownerName: "_0123456789abcdef")
        let held = CKRecord(recordType: CloudRecord.recordType, recordID: CKRecord.ID(recordName: "held", zoneID: heldZone))
        held["unrelated"] = "kept out of the system fields"
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        held.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        let sent = CloudRecord(name: "held", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))

        let record = sent.record(in: zone, systemFields: archiver.encodedData)

        #expect(record.recordID == held.recordID)
        #expect(record.creationDate == held.creationDate)
        #expect(record["unrelated"] == nil)
        #expect(CloudRecord(record) == sent)
    }

    @Test func systemFieldsThatDoNotDecodeMakeANewRecord() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let sent = CloudRecord(name: "name", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))

        let record = sent.record(in: zone, systemFields: Data([1, 2, 3]))

        #expect(record.recordID == CKRecord.ID(recordName: "name", zoneID: zone))
        #expect(CloudRecord(record) == sent)
    }

    @Test func theSystemFieldsOfAnotherRecordTypeMakeANewRecord() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let other = CKRecord(recordType: "Device", recordID: CKRecord.ID(recordName: "other", zoneID: zone))
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        other.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        let sent = CloudRecord(name: "name", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))

        let record = sent.record(in: zone, systemFields: archiver.encodedData)

        #expect(record.recordID == CKRecord.ID(recordName: "name", zoneID: zone))
        #expect(record.recordType == CloudRecord.recordType)
    }

    @Test(arguments: ["layout", "keyIdentifier", "payload"])
    func aRecordWithoutAFieldIsNotOneOfOurs(field: String) {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let record = CloudRecord(name: "name", layout: 1, keyIdentifier: Data([1]), payload: Data([2])).record(
            in: zone,
            systemFields: nil
        )
        record[field] = nil

        let actual = CloudRecord(record)

        #expect(actual == nil)
    }

    @Test func aRecordOfAnotherTypeIsNotOneOfOurs() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let record = CKRecord(recordType: "Device", recordID: CKRecord.ID(recordName: "name", zoneID: zone))
        record["layout"] = Int64(1)
        record["keyIdentifier"] = Data([1])
        record["payload"] = Data([2])

        let actual = CloudRecord(record)

        #expect(actual == nil)
    }
}
