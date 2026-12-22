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

    // The sleep's stages read parts of the sleep analysis; every other kind is a type of its own.
    @Test func onlyTheSleepsStagesShareAHealthKitType() {
        let expected: Set<Set<HealthDataType>> = [
            [.sleep, .sleepInBed, .sleepAwake, .deepSleep, .remSleep]
        ]

        let actual = Set(Dictionary(grouping: HealthDataType.allCases, by: \.objectType).values.map(Set.init).filter { $0.count > 1 })

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKCategoryValueSleepAnalysis.asleepUnspecified, true),
        (.asleepCore, true),
        (.asleepDeep, true),
        (.asleepREM, true),
        (.inBed, false),
        (.awake, false)
    ])
    func sleepIsReadAsTimeAsleepInAnyStageAndNotTimeInBedOrAwake(stage: HKCategoryValueSleepAnalysis, isAsleep: Bool) {
        let sample = HKCategorySample(
            type: HKCategoryType(.sleepAnalysis),
            value: stage.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_310_800)
        )
        let expected = isAsleep
            ? HealthSample(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_310_800), value: 1)
            : nil

        let actual = HealthSample(sample, of: .sleep)

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKCategoryValueVaginalBleeding.unspecified, 1.0),
        (.light, 1),
        (.medium, 1),
        (.heavy, 1),
        (.none, 0)
    ])
    func menstrualFlowIsOneForFlowOfAnyAmountAndZeroForARecordOfNone(flow: HKCategoryValueVaginalBleeding, expected: Double) {
        let sample = HKCategorySample(
            type: HKCategoryType(.menstrualFlow),
            value: flow.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_386_400),
            metadata: [HKMetadataKeyMenstrualCycleStart: false]
        )

        let actual = HealthSample(sample, of: .menstrualFlow)?.value

        #expect(actual == expected)
    }

    @Test(arguments: [HKCategoryTypeIdentifier.nausea, .dizziness, .fatigue])
    func aSeveritySymptomCountsUnlessItIsRecordedAsNotPresent(identifier: HKCategoryTypeIdentifier) throws {
        let types: [HKCategoryTypeIdentifier: HealthDataType] = [.nausea: .nausea, .dizziness: .dizziness, .fatigue: .fatigue]
        let type = try #require(types[identifier])
        func sample(_ value: HKCategoryValueSeverity) -> HKCategorySample {
            HKCategorySample(
                type: HKCategoryType(identifier),
                value: value.rawValue,
                start: Date(timeIntervalSince1970: 1_797_300_000),
                end: Date(timeIntervalSince1970: 1_797_303_600)
            )
        }
        let expectedPresent = HealthSample(
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_303_600),
            value: 1
        )

        let actualValues = [HKCategoryValueSeverity.unspecified, .mild, .moderate, .severe].map { HealthSample(sample($0), of: type) }
        let actualNotPresent = HealthSample(sample(.notPresent), of: type)

        #expect(actualValues == Array(repeating: expectedPresent, count: 4))
        #expect(actualNotPresent == nil)
    }

    @Test(arguments: [
        (HKCategoryValueAppetiteChanges.unspecified, true),
        (.decreased, true),
        (.increased, true),
        (.noChange, false)
    ])
    func anAppetiteChangeCountsUnlessItIsRecordedAsNoChange(value: HKCategoryValueAppetiteChanges, counts: Bool) {
        let sample = HKCategorySample(
            type: HKCategoryType(.appetiteChanges),
            value: value.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_303_600)
        )

        let actual = HealthSample(sample, of: .appetiteChanges) != nil

        #expect(actual == counts)
    }

    @Test(arguments: [(HKCategoryValuePresence.present, true), (.notPresent, false)])
    func aMoodChangeCountsUnlessItIsRecordedAsNotPresent(value: HKCategoryValuePresence, counts: Bool) {
        let sample = HKCategorySample(
            type: HKCategoryType(.moodChanges),
            value: value.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_303_600)
        )

        let actual = HealthSample(sample, of: .moodChanges) != nil

        #expect(actual == counts)
    }

    @Test func aCategoryRecordReadAsAQuantityKindGivesNoSample() {
        let sample = HKCategorySample(
            type: HKCategoryType(.nausea),
            value: HKCategoryValueSeverity.mild.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_303_600)
        )

        let actual = HealthSample(sample, of: .steps)

        #expect(actual == nil)
    }

    @Test func aStateOfMindLogIsReadAsItsValenceAtItsMoment() {
        let sample = HKStateOfMind(
            date: Date(timeIntervalSince1970: 1_797_300_000),
            kind: .momentaryEmotion,
            valence: -0.4,
            labels: [.stressed],
            associations: [.work]
        )
        let expected = HealthSample(
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_300_000),
            value: -0.4,
            stateOfMindGroups: [.tense, .aboutWork]
        )

        let actual = HealthSample(sample)

        #expect(actual == expected)
    }

    // HealthKit's own predicate, evaluated on unsaved samples: any sample that overlaps the interval,
    // one that ends at its start included and one that starts at its end left out.
    @Test func theFeatureReadMatchesSamplesThatOverlapTheInterval() {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        let spans: [(TimeInterval, TimeInterval)] = [
            (1_797_290_000, 1_797_300_000),
            (1_797_290_000, 1_797_300_001),
            (1_797_350_000, 1_797_350_000),
            (1_797_399_999, 1_797_410_000),
            (1_797_400_000, 1_797_410_000),
            (1_797_290_000, 1_797_410_000)
        ]
        let samples = spans.map { start, end in
            HKCategorySample(
                type: HKCategoryType(.nausea),
                value: HKCategoryValueSeverity.mild.rawValue,
                start: Date(timeIntervalSince1970: start),
                end: Date(timeIntervalSince1970: end)
            )
        }
        let expected = [true, true, true, true, false, true]

        let sut = NSPredicate.samples(overlapping: interval)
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

    // A HealthKit query cancelled with its task throws Foundation's user-cancelled error.
    @Test func aQueryCancelledWithFoundationsUserCancelledErrorThrowsCancellationError() {
        let error = CocoaError(.userCancelled)

        let actual = HealthServiceError.translating(healthKitError: error, otherwise: .cannotRead)

        #expect(actual is CancellationError)
    }

    @Test func swiftsCancellationErrorStaysACancellationError() {
        let error = CancellationError()

        let actual = HealthServiceError.translating(healthKitError: error, otherwise: .cannotRead)

        #expect(actual is CancellationError)
    }

    @Test(arguments: [
        (HKError.Code.errorHealthDataUnavailable, HealthServiceError.unavailable),
        (.errorHealthDataRestricted, .unavailable),
        (.errorAuthorizationDenied, .notAuthorized),
        (.errorAuthorizationNotDetermined, .notAuthorized),
        (.errorDatabaseInaccessible, .cannotRead)
    ])
    func healthKitsErrorsAreTheServicesOwnAndAnyOtherIsTheFallback(code: HKError.Code, expected: HealthServiceError) {
        let error = HKError(code)

        let actual = HealthServiceError.translating(healthKitError: error, otherwise: .cannotRead) as? HealthServiceError

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKMedicationDoseEvent.LogStatus.notInteracted, StoredMedicationDose.LogStatus.notInteracted),
        (.notificationNotSent, .notificationNotSent),
        (.snoozed, .snoozed),
        (.taken, .taken),
        (.skipped, .skipped),
        (.notLogged, .notLogged)
    ])
    func eachLogStatusOfHealthKitsIsTheStoresOwn(status: HKMedicationDoseEvent.LogStatus, expected: StoredMedicationDose.LogStatus) {
        let actual = StoredMedicationDose.LogStatus(status)

        #expect(actual == expected)
    }

    @Test func aLogStatusALaterSDKAddsIsNotTaken() throws {
        let unknown = try #require(HKMedicationDoseEvent.LogStatus(rawValue: 999))
        let expected = StoredMedicationDose.LogStatus.notLogged

        let actual = StoredMedicationDose.LogStatus(unknown)

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKMedicationDoseEvent.ScheduleType.asNeeded, MedicationDose.ScheduleType.asNeeded),
        (.schedule, .schedule)
    ])
    func eachScheduleTypeOfHealthKitsIsTheDosesOwn(type: HKMedicationDoseEvent.ScheduleType, expected: MedicationDose.ScheduleType) {
        let actual = MedicationDose.ScheduleType(type)

        #expect(actual == expected)
    }

    @Test func aScheduleTypeALaterSDKAddsIsAsNeeded() throws {
        let unknown = try #require(HKMedicationDoseEvent.ScheduleType(rawValue: 999))
        let expected = MedicationDose.ScheduleType.asNeeded

        let actual = MedicationDose.ScheduleType(unknown)

        #expect(actual == expected)
    }

    @Test func anotherFoundationErrorIsTheFallback() {
        let error = CocoaError(.fileReadNoSuchFile)
        let expected = HealthServiceError.cannotSave

        let actual = HealthServiceError.translating(healthKitError: error, otherwise: .cannotSave) as? HealthServiceError

        #expect(actual == expected)
    }
}
#endif
