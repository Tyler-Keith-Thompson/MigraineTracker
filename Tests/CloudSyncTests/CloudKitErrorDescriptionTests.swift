import CloudKit
import Foundation
import Generators
import CloudSync
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// What a failed CloudKit call leaves in the log: codes, names, domains and counts, never a record's
// or zone's name or the error's own words.
@Suite
struct CloudKitErrorDescriptionTests {
    @Test(arguments: [
        (CKError.Code.networkFailure, "CKError 4 networkFailure"),
        (.serverRejectedRequest, "CKError 15 serverRejectedRequest"),
        (.quotaExceeded, "CKError 25 quotaExceeded"),
        (.internalError, "CKError 1 internalError"),
        (.participantAlreadyInvited, "CKError 37 participantAlreadyInvited")
    ])
    func aCloudKitErrorIsDescribedByItsCodeAndName(code: CKError.Code, expected: String) {
        let actual = CloudKitErrorDescription(CKError(code)).description

        #expect(actual == expected)
    }

    @Test func aCodeWithNoKnownNameIsDescribedByItsNumber() throws {
        let code = try #require(CKError.Code(rawValue: 999))
        let expected = "CKError 999 unknown"

        let actual = CloudKitErrorDescription(CKError(code)).description

        #expect(actual == expected)
    }

    @Test func aPartialFailureCountsEachOfItsItemsCodes() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let failure = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [
                CKRecord.ID(recordName: "a", zoneID: zone): CKError(.batchRequestFailed),
                CKRecord.ID(recordName: "b", zoneID: zone): CKError(.serverRecordChanged),
                CKRecord.ID(recordName: "c", zoneID: zone): CKError(.batchRequestFailed),
                CKRecord.ID(recordName: "d", zoneID: zone): CKError(.batchRequestFailed)
            ]
        ])
        let expected = "CKError 2 partialFailure: 3x CKError 22 batchRequestFailed, 1x CKError 14 serverRecordChanged"

        let actual = CloudKitErrorDescription(failure).description

        #expect(actual == expected)
    }

    @Test func aPartialFailureListsOnlyItsFirstFewCodesAndCountsTheRest() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let codes: [CKError.Code] = [
            .batchRequestFailed, .batchRequestFailed, .batchRequestFailed, .quotaExceeded, .quotaExceeded,
            .unknownItem, .serverRecordChanged, .limitExceeded
        ]
        let items = Dictionary(uniqueKeysWithValues: codes.enumerated().map { index, code in
            (CKRecord.ID(recordName: "\(index)", zoneID: zone), CKError(code))
        })
        let failure = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: items])
        // Ties go by the text: "CKError 11" sorts before "CKError 14" and "CKError 27".
        let expected = "CKError 2 partialFailure: 3x CKError 22 batchRequestFailed, 2x CKError 25 quotaExceeded, "
            + "1x CKError 11 unknownItem, 2 more"

        let actual = CloudKitErrorDescription(failure).description

        #expect(actual == expected)
    }

    @Test func aPartialFailureNamingNoItemsIsDescribedByItsOwnCode() {
        let expected = "CKError 2 partialFailure"

        let actual = CloudKitErrorDescription(CKError(.partialFailure)).description

        #expect(actual == expected)
    }

    @Test func aPartialFailureWithAnEmptyListOfItemsIsDescribedByItsOwnCode() {
        let failure = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [CKRecord.ID: any Error]()])
        let expected = "CKError 2 partialFailure"

        let actual = CloudKitErrorDescription(failure).description

        #expect(actual == expected)
    }

    @Test func aPartialFailuresItemThatIsNotACloudKitErrorIsDescribedByItsDomainAndCode() {
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let failure = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [CKRecord.ID(recordName: "a", zoneID: zone): NSError(domain: NSCocoaErrorDomain, code: 4)]
        ])
        let expected = "CKError 2 partialFailure: 1x NSCocoaErrorDomain 4"

        let actual = CloudKitErrorDescription(failure).description

        #expect(actual == expected)
    }

    @Test func anErrorThatIsNotACloudKitErrorIsDescribedByItsDomainAndCode() {
        let error = NSError(domain: NSURLErrorDomain, code: -1009, userInfo: [NSLocalizedDescriptionKey: "offline"])
        let expected = "NSURLErrorDomain -1009"

        let actual = CloudKitErrorDescription(error).description

        #expect(actual == expected)
    }

    @Test func itemsErrorsAreEachCountedByCode() {
        let errors: [any Error] = [CKError(.batchRequestFailed), CKError(.quotaExceeded), CKError(.batchRequestFailed)]
        let expected = "2x CKError 22 batchRequestFailed, 1x CKError 25 quotaExceeded"

        let actual = CloudKitErrorDescription(items: errors).description

        #expect(actual == expected)
    }

    @Test func noItemsErrorsAreDescribedAsNone() {
        let expected = "no errors"

        let actual = CloudKitErrorDescription(items: []).description

        #expect(actual == expected)
    }

    @Test func noRecordNameZoneNameOrDescriptionAppearsInTheText() {
        let zone = CKRecordZone.ID(zoneName: "secret-zone", ownerName: CKCurrentUserDefaultName)
        let record = CKRecord.ID(recordName: "secret-record", zoneID: zone)
        let item = CKError(.serverRecordChanged, userInfo: [
            NSLocalizedDescriptionKey: "secret-item-description",
            CKErrorRetryAfterKey: 7,
            "ServerErrorDescription": "secret-server-words"
        ])
        let failure = CKError(.partialFailure, userInfo: [
            NSLocalizedDescriptionKey: "secret-description",
            CKPartialErrorsByItemIDKey: [record: item],
            "RecordName": "secret-record",
            "ZoneName": "secret-zone"
        ])
        // Every string the error carries starts with "secret".
        let secret = "secret"

        let actual = [CloudKitErrorDescription(failure).description, CloudKitErrorDescription(item).description]

        for text in actual {
            #expect(!text.contains(secret))
        }
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`.
    @Test("Any items' errors are counted as the naive count says, the most first", .tags(.randomized))
    func anyItemsErrorsAreCountedAsTheNaiveCountSays() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let rawValues = (0 ..< generator.integer(in: 1 ... 40)).map { _ in generator.integer(in: 1 ... 37) }
            let errors: [any Error] = rawValues.compactMap { CKError.Code(rawValue: $0).map { CKError($0) } }
            // The naive count: each error's own text and how many items have it, the most first, ties by text.
            var counts: [String: Int] = [:]
            for error in errors {
                counts[CloudKitErrorDescription(error).description, default: 0] += 1
            }
            let ordered = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            let listed = ordered.prefix(3).map { "\($0.value)x \($0.key)" }
            let expected = (listed + (ordered.count > 3 ? ["\(ordered.count - 3) more"] : [])).joined(separator: ", ")

            let actual = CloudKitErrorDescription(items: errors).description

            #expect(actual == expected)
        }
    }
}
