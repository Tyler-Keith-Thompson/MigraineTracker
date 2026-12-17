// What the iOS store builds for HealthKit and reads back from it, checked without the store
// itself: the test host has no HealthKit entitlement to save, delete or read with, but HealthKit's
// samples and predicates are plain values it makes without one. The Mac has no Health app, so
// these run in the simulator alone.
#if canImport(HealthKit) && os(iOS)
import Foundation
import HealthKit
import HealthService
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HealthKitTranslationTests {
    @Test func aHeadacheIsSavedWithItsTimesSeverityAndSyncMetadataAsEnteredByThePerson() {
        let sample = HeadacheSample(
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: Date(timeIntervalSince1970: 1_797_356_520),
            severity: .moderate,
            syncIdentifier: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11",
            syncVersion: 3
        )
        let expectedType = HKCategoryType(.headache)
        let expectedStart = Date(timeIntervalSince1970: 1_797_349_320)
        let expectedEnd = Date(timeIntervalSince1970: 1_797_356_520)
        let expectedValue = HKCategoryValueSeverity.moderate.rawValue
        let expectedIdentifier = "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11"
        let expectedVersion = 3

        let actual = HKCategorySample.headache(sample)

        #expect(actual.categoryType == expectedType)
        #expect(actual.startDate == expectedStart)
        #expect(actual.endDate == expectedEnd)
        #expect(actual.value == expectedValue)
        #expect(actual.metadata?[HKMetadataKeySyncIdentifier] as? String == expectedIdentifier)
        #expect((actual.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue == expectedVersion)
        #expect((actual.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue == true)
    }

    @Test(arguments: [
        (HeadacheSeverity.unspecified, HKCategoryValueSeverity.unspecified),
        (.notPresent, .notPresent),
        (.mild, .mild),
        (.moderate, .moderate),
        (.severe, .severe)
    ])
    func eachSeverityIsSavedAsHealthKitsValue(severity: HeadacheSeverity, expected: HKCategoryValueSeverity) {
        let sample = HeadacheSample(
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: Date(timeIntervalSince1970: 1_797_349_320),
            severity: severity,
            syncIdentifier: "id",
            syncVersion: 1
        )
        let expectedValue = expected.rawValue

        let actual = HKCategorySample.headache(sample).value

        #expect(actual == expectedValue)
    }

    @Test(arguments: [
        (HKCategoryValueSeverity.unspecified, HeadacheSeverity.unspecified),
        (.notPresent, .notPresent),
        (.mild, .mild),
        (.moderate, .moderate),
        (.severe, .severe)
    ])
    func eachOfHealthKitsSeveritiesIsReadBackAsTheStoresOwn(value: HKCategoryValueSeverity, expected: HeadacheSeverity) {
        let sample = HKCategorySample(
            type: HKCategoryType(.headache),
            value: value.rawValue,
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: Date(timeIntervalSince1970: 1_797_356_520)
        )

        let actual = StoredHeadache(sample, sourceBundleIdentifier: "com.example.other", app: "com.example.app")

        #expect(actual.severity == expected)
    }

    @Test func aHeadacheReadBackKeepsItsTimesAndSaysWhetherThisAppSavedIt() {
        let sample = HKCategorySample(
            type: HKCategoryType(.headache),
            value: HKCategoryValueSeverity.mild.rawValue,
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: Date(timeIntervalSince1970: 1_797_356_520)
        )
        let expectedOwn = StoredHeadache(
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: Date(timeIntervalSince1970: 1_797_356_520),
            severity: .mild,
            isFromThisApp: true
        )
        let expectedOther = StoredHeadache(
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: Date(timeIntervalSince1970: 1_797_356_520),
            severity: .mild,
            isFromThisApp: false
        )

        let actualOwn = StoredHeadache(sample, sourceBundleIdentifier: "com.example.app", app: "com.example.app")
        let actualOther = StoredHeadache(sample, sourceBundleIdentifier: "com.example.other", app: "com.example.app")

        #expect(actualOwn == expectedOwn)
        #expect(actualOther == expectedOther)
    }

    // HealthKit's own predicate, evaluated on unsaved samples: a start at the interval's start is
    // inside, one at its end is not, which is why the service asks the store for a second more.
    @Test func theReadMatchesSamplesThatStartedFromTheIntervalsStartUpToButNotAtItsEnd() {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        let starts: [TimeInterval] = [1_797_299_999, 1_797_300_000, 1_797_399_999, 1_797_400_000]
        let samples = starts.map { start in
            HKCategorySample(
                type: HKCategoryType(.headache),
                value: HKCategoryValueSeverity.mild.rawValue,
                start: Date(timeIntervalSince1970: start),
                end: Date(timeIntervalSince1970: start + 7_200)
            )
        }
        let expected = [false, true, true, false]

        let sut = NSPredicate.headaches(startedIn: interval)
        let actual = samples.map { sut.evaluate(with: $0) }

        #expect(actual == expected)
    }

    // The store adds this app's source to it, which the test host has none of to build.
    @Test func aDeletionMatchesTheSamplesWithTheSyncIdentifierAlone() {
        let identifiers: [String?] = ["9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11", "0C6E2A9D-1B7F-4E35-8A42-D5F1C3B9E870", nil]
        let samples = identifiers.map { identifier in
            HKCategorySample(
                type: HKCategoryType(.headache),
                value: HKCategoryValueSeverity.mild.rawValue,
                start: Date(timeIntervalSince1970: 1_797_349_320),
                end: Date(timeIntervalSince1970: 1_797_356_520),
                metadata: identifier.map { [HKMetadataKeySyncIdentifier: $0, HKMetadataKeySyncVersion: 1] }
            )
        }
        let expected = [true, false, false]

        let sut = NSPredicate.headaches(syncIdentifier: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11")
        let actual = samples.map { sut.evaluate(with: $0) }

        #expect(actual == expected)
    }
}
#endif
