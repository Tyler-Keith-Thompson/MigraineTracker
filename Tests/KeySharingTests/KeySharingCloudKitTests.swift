import CloudKit
import Foundation
import KeySharing
import Testing

// What the CloudKit adapter decides itself: how a CKError reads, how each record is laid out in a
// CKRecord and read back, and how records are named. No test reaches iCloud: CloudKit refuses a
// process without the app's iCloud entitlement.
@Suite
struct KeySharingCloudKitTests {
    @Test(arguments: [
        (CKError.Code.networkUnavailable, KeySharingError.networkFailure),
        (.networkFailure, .networkFailure),
        (.serviceUnavailable, .networkFailure),
        (.requestRateLimited, .networkFailure),
        (.zoneBusy, .networkFailure),
        (.quotaExceeded, .quotaExceeded),
        (.notAuthenticated, .notAuthenticated),
        (.accountTemporarilyUnavailable, .notAuthenticated),
        (.zoneNotFound, .zoneMissing),
        (.userDeletedZone, .zoneMissing),
        (.operationCancelled, .cancelled),
        (.internalError, .failure),
        (.batchRequestFailed, .failure)
    ])
    func aCloudKitErrorMeansWhatItsCodeSays(code: CKError.Code, expected: KeySharingError) {
        let actual = KeySharingError(CKError(code))

        #expect(actual == expected)
    }

    @Test func aPartialFailureMeansWhatItsFirstItemThatFailedForItsOwnReasonSays() {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let failure = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [
                CKRecord.ID(recordName: "a", zoneID: zone): CKError(.batchRequestFailed),
                CKRecord.ID(recordName: "b", zoneID: zone): CKError(.quotaExceeded)
            ]
        ])
        let expected = KeySharingError.quotaExceeded

        let actual = KeySharingError(failure)

        #expect(actual == expected)
    }

    @Test func aPartialFailureOfOtherItemsFailuresAloneMeansFailure() {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let failure = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [CKRecord.ID(recordName: "a", zoneID: zone): CKError(.batchRequestFailed)]
        ])
        let expected = KeySharingError.failure

        let actual = KeySharingError(failure)

        #expect(actual == expected)
    }

    @Test func aPartialFailureNamingNoItemsMeansFailure() {
        let expected = KeySharingError.failure

        let actual = KeySharingError(CKError(.partialFailure))

        #expect(actual == expected)
    }

    @Test func anItemThatFailedOnlyForItsBatchIsPassedOverForOneThatFailedForItsOwnReason() {
        let errors: [any Error] = [CKError(.batchRequestFailed), CKError(.quotaExceeded)]
        let expected = KeySharingError.quotaExceeded

        let actual = KeySharingError.mostTelling(errors)

        #expect(actual == expected)
    }

    @Test func noErrorsMeanNothing() {
        let actual = KeySharingError.mostTelling([])

        #expect(actual == nil)
    }

    @Test func aKeySharingErrorMeansItselfAndAnyOtherErrorMeansFailure() {
        let expected: [KeySharingError] = [.zoneMissing, .failure]

        let actual = [KeySharingError(KeySharingError.zoneMissing), KeySharingError(CocoaError(.fileReadUnknown))]

        #expect(actual == expected)
    }

    @Test func aCancellationErrorMeansCancelled() {
        let expected = KeySharingError.cancelled

        let actual = KeySharingError(CancellationError())

        #expect(actual == expected)
    }

    @Test func aDeviceReadsBackFromItsRecordNamedByItsIdentifierInItsZone() throws {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let expected = DeviceRecord(publicKey: Data([1, 2, 3]), kind: .iPad, firstSeen: Date(timeIntervalSince1970: 1_000))

        let record = expected.record(in: zone)
        let actual = try DeviceRecord(record)

        #expect(actual == expected)
        #expect(record.recordType == "Device")
        #expect(record.recordID.recordName == expected.identifier)
        #expect(record.recordID.zoneID == zone)
    }

    @Test func anEnvelopeReadsBackFromItsRecordNamedByItsDeviceAndKeyInItsZone() throws {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let expected = WrappedKeyRecord(device: "ab", keyIdentifier: Data([0, 1, 255]), envelope: Data([9, 9]))
        let expectedName = "ab.0001ff"

        let record = expected.record(in: zone)
        let actual = try WrappedKeyRecord(record)

        #expect(actual == expected)
        #expect(record.recordType == "WrappedKey")
        #expect(record.recordID.recordName == expectedName)
        #expect(record.recordID.zoneID == zone)
    }

    @Test(arguments: ["publicKey", "kind", "firstSeen"])
    func aDeviceRecordLackingAFieldThrowsFailure(field: String) {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let record = DeviceRecord(publicKey: Data([1]), kind: .mac, firstSeen: Date(timeIntervalSince1970: 0)).record(in: zone)
        record[field] = nil
        let expected = KeySharingError.failure

        let actual = #expect(throws: KeySharingError.self) { try DeviceRecord(record) }

        #expect(actual == expected)
    }

    @Test(arguments: ["device", "keyIdentifier", "envelope"])
    func anEnvelopeRecordLackingAFieldThrowsFailure(field: String) {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let record = WrappedKeyRecord(device: "a", keyIdentifier: Data([1]), envelope: Data([2])).record(in: zone)
        record[field] = nil
        let expected = KeySharingError.failure

        let actual = #expect(throws: KeySharingError.self) { try WrappedKeyRecord(record) }

        #expect(actual == expected)
    }

    @Test func eachRecordOfTheOtherTypeThrowsFailure() {
        let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
        let device = DeviceRecord(publicKey: Data([1]), kind: .mac, firstSeen: Date(timeIntervalSince1970: 0)).record(in: zone)
        let envelope = WrappedKeyRecord(device: "a", keyIdentifier: Data([1]), envelope: Data([2])).record(in: zone)
        let expected: [KeySharingError?] = [.failure, .failure]

        let asEnvelope = #expect(throws: KeySharingError.self) { try WrappedKeyRecord(device) }
        let asDevice = #expect(throws: KeySharingError.self) { try DeviceRecord(envelope) }
        let actual = [asEnvelope, asDevice]

        #expect(actual == expected)
    }

    // SHA-256 of no bytes is e3b0c442 98fc1c14 9afbf4c8 996fb924 27ae41e4 ...; the name is its
    // first 16 bytes.
    @Test func aDeviceIsNamedByTheFirstHalfOfItsKeysSHA256InLowercaseHex() {
        let expected = "e3b0c44298fc1c149afbf4c8996fb924"

        let actual = DeviceRecord.identifier(of: Data())

        #expect(actual == expected)
    }

    @Test func aRecordIsNamedAfterItsKeyOnlyWhenItsNameIsItsKeysHash() {
        let named = DeviceRecord(publicKey: Data([1]), kind: .mac, firstSeen: Date(timeIntervalSince1970: 0))
        let misnamed = DeviceRecord(
            identifier: DeviceRecord.identifier(of: Data([2])),
            publicKey: Data([1]),
            kind: "Mac",
            firstSeen: Date(timeIntervalSince1970: 0)
        )
        let expected = [true, false]

        let actual = [named.isNamedAfterItsKey, misnamed.isNamedAfterItsKey]

        #expect(actual == expected)
    }

    @Test func anEnvelopeIsBoundToItsDevicesNameInUTF8ThenItsKeysIdentifier() {
        let expected = Data([0x61, 0x62, 0, 1])

        let actual = WrappedKeyRecord(device: "ab", keyIdentifier: Data([0, 1]), envelope: Data()).authenticatedData

        #expect(actual == expected)
    }

    @MainActor
    @Test func aDeviceNamesItsOwnKind() {
        #if os(macOS)
            let expected = DeviceKind.mac
        #else
            let expected = DeviceKind.iPhone
        #endif

        let actual = DeviceKind.current

        #expect(actual == expected)
    }
}
