// What the iOS store reads back from HealthKit for the kinds beyond the first twenty, and what the
// features' sheet asks for, checked on HealthKit's own unsaved values. The Mac has no Health app, so
// these run in the simulator alone.
#if canImport(HealthKit) && os(iOS)
import Foundation
import HealthKit
import HealthService
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HealthKitFeatureTranslationTests {
    // The sheet asks for every kind's type; the headache's is the app's own access, never a
    // feature's.
    @Test func theFeaturesKindsAreReadFromTheirOwnTypesAndNoneFromTheHeadaches() {
        let expected: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis), HKQuantityType(.appleSleepingBreathingDisturbances), HKCategoryType(.lowerBackPain),
            HKCategoryType(.wheezing), HKCategoryType(.bladderIncontinence), HKCategoryType(.ovulationTestResult),
            HKCategoryType(.contraceptive), HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryFatTotal),
            HKQuantityType(.bloodPressureSystolic), HKQuantityType(.bloodGlucose), HKQuantityType(.heartRate),
            HKCategoryType(.highHeartRateEvent), HKQuantityType(.vo2Max), HKQuantityType(.physicalEffort),
            HKQuantityType(.bodyMass), HKCategoryType(.mindfulSession), HKObjectType.stateOfMindType(),
            HKQuantityType(.headphoneAudioExposure), HKQuantityType(.uvExposure)
        ]

        let actual = Set(HealthDataType.allCases.map(\.objectType))

        #expect(expected.isSubset(of: actual))
        #expect(!actual.contains(HKCategoryType(.headache)))
    }

    @Test(arguments: [
        (HealthDataType.sleepInBed, HKCategoryValueSleepAnalysis.inBed),
        (.sleepAwake, .awake),
        (.deepSleep, .asleepDeep),
        (.remSleep, .asleepREM)
    ])
    func eachSleepStageKindReadsItsOwnStageAlone(type: HealthDataType, stage: HKCategoryValueSleepAnalysis) {
        let stages: [HKCategoryValueSleepAnalysis] = [.inBed, .awake, .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM]
        let expected = stages.map { $0 == stage }

        let actual = stages.map { value in
            HealthSample(
                HKCategorySample(
                    type: HKCategoryType(.sleepAnalysis),
                    value: value.rawValue,
                    start: Date(timeIntervalSince1970: 1_797_300_000),
                    end: Date(timeIntervalSince1970: 1_797_303_600)
                ),
                of: type
            )?.value == 1
        }

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKCategoryTypeIdentifier.lowerBackPain, HealthDataType.lowerBackPain), (.chestTightnessOrPain, .chestTightnessOrPain),
        (.hotFlashes, .hotFlashes), (.nightSweats, .nightSweats), (.chills, .chills), (.fever, .fever),
        (.abdominalCramps, .abdominalCramps), (.bloating, .bloating), (.constipation, .constipation), (.diarrhea, .diarrhea),
        (.memoryLapse, .memoryLapse), (.runnyNose, .runnyNose), (.sinusCongestion, .sinusCongestion), (.soreThroat, .soreThroat),
        (.coughing, .coughing), (.wheezing, .wheezing), (.acne, .acne), (.breastPain, .breastPain), (.pelvicPain, .pelvicPain),
        (.skippedHeartbeat, .skippedHeartbeat), (.rapidPoundingOrFlutteringHeartbeat, .rapidPoundingOrFlutteringHeartbeat),
        (.shortnessOfBreath, .shortnessOfBreath), (.vomiting, .vomiting), (.heartburn, .heartburn), (.lossOfSmell, .lossOfSmell),
        (.lossOfTaste, .lossOfTaste), (.generalizedBodyAche, .generalizedBodyAche), (.fainting, .fainting),
        (.vaginalDryness, .vaginalDryness), (.hairLoss, .hairLoss), (.drySkin, .drySkin), (.bladderIncontinence, .bladderIncontinence)
    ])
    func aSeveritySymptomCountsUnlessItIsRecordedAsNotPresent(identifier: HKCategoryTypeIdentifier, type: HealthDataType) {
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

        #expect(type.objectType == HKCategoryType(identifier))
        #expect(actualValues == Array(repeating: expectedPresent, count: 4))
        #expect(actualNotPresent == nil)
    }

    @Test(arguments: [(HKCategoryValuePresence.present, true), (.notPresent, false)])
    func aChangeInSleepCountsUnlessItIsRecordedAsNotPresent(value: HKCategoryValuePresence, counts: Bool) {
        let sample = HKCategorySample(
            type: HKCategoryType(.sleepChanges),
            value: value.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_303_600)
        )

        let actual = HealthSample(sample, of: .sleepChanges) != nil

        #expect(actual == counts)
    }

    @Test(arguments: [
        (HKCategoryValueOvulationTestResult.luteinizingHormoneSurge, 1.0),
        (.negative, 0),
        (.indeterminate, 0),
        (.estrogenSurge, 0)
    ])
    func anOvulationTestIsOneForASurgeOfLuteinizingHormoneAndZeroForAnyOtherResult(result: HKCategoryValueOvulationTestResult, expected: Double) {
        let sample = HKCategorySample(
            type: HKCategoryType(.ovulationTestResult),
            value: result.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_300_000)
        )

        let actual = HealthSample(sample, of: .ovulationTestResult)?.value

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKCategoryValueCervicalMucusQuality.dry, 1.0),
        (.sticky, 2),
        (.creamy, 3),
        (.watery, 4),
        (.eggWhite, 5)
    ])
    func theCervicalMucusIsItsQualityFromOneDryToFiveEggWhite(quality: HKCategoryValueCervicalMucusQuality, expected: Double) {
        let sample = HKCategorySample(
            type: HKCategoryType(.cervicalMucusQuality),
            value: quality.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_300_000)
        )

        let actual = HealthSample(sample, of: .cervicalMucusQuality)?.value

        #expect(actual == expected)
    }

    @Test(arguments: [
        (HKCategoryTypeIdentifier.intermenstrualBleeding, HealthDataType.intermenstrualBleeding),
        (.contraceptive, .contraceptive),
        (.pregnancy, .pregnancy),
        (.lactation, .lactation),
        (.sexualActivity, .sexualActivity),
        (.highHeartRateEvent, .highHeartRateEvent)
    ])
    func aRecordThatOnlySaysSomethingHappenedIsOne(identifier: HKCategoryTypeIdentifier, type: HealthDataType) {
        let value = identifier == .contraceptive ? HKCategoryValueContraceptive.oral.rawValue : HKCategoryValue.notApplicable.rawValue
        let sample = HKCategorySample(
            type: HKCategoryType(identifier),
            value: value,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_386_400)
        )
        let expected = HealthSample(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_386_400), value: 1)

        let actual = HealthSample(sample, of: type)

        #expect(type.objectType == HKCategoryType(identifier))
        #expect(actual == expected)
    }

    @Test func aMindfulSessionIsItsMinutes() {
        let sample = HKCategorySample(
            type: HKCategoryType(.mindfulSession),
            value: HKCategoryValue.notApplicable.rawValue,
            start: Date(timeIntervalSince1970: 1_797_300_000),
            end: Date(timeIntervalSince1970: 1_797_300_900)
        )
        let expected: Double = 15

        let actual = HealthSample(sample, of: .mindfulSession)?.value

        #expect(actual == expected)
    }

    @Test func aStateOfMindLogCarriesEachGroupItsLabelsOrAssociationsFallInAndNoOther() {
        let sample = HKStateOfMind(
            date: Date(timeIntervalSince1970: 1_797_300_000),
            kind: .momentaryEmotion,
            valence: -0.4,
            labels: [.stressed, .irritated],
            associations: [.tasks, .family]
        )
        let expected: Set<StateOfMindGroup> = [.tense, .irritable, .aboutWork]

        let actual = HealthSample(sample).stateOfMindGroups

        #expect(actual == expected)
    }

    @Test(arguments: [
        ([HKStateOfMind.Label.sad], [HKStateOfMind.Association](), StateOfMindGroup.low),
        ([.calm], [], .relaxed),
        ([.happy], [.health], .aboutHealth),
        ([.angry], [], .irritable),
        ([.worried], [], .tense),
        ([.content], [.money], .aboutWork)
    ])
    func eachGroupReadsItsOwnLabelsAndAssociations(
        labels: [HKStateOfMind.Label],
        associations: [HKStateOfMind.Association],
        group: StateOfMindGroup
    ) {
        let sample = HKStateOfMind(
            date: Date(timeIntervalSince1970: 1_797_300_000),
            kind: .dailyMood,
            valence: 0.2,
            labels: labels,
            associations: associations
        )

        let actual = HealthSample(sample).stateOfMindGroups

        #expect(actual.contains(group))
    }

    @Test func aStateOfMindLogWithNoGroupsLabelOrAssociationCarriesNone() {
        let sample = HKStateOfMind(
            date: Date(timeIntervalSince1970: 1_797_300_000),
            kind: .dailyMood,
            valence: 0.6,
            labels: [.happy],
            associations: [.family]
        )

        let actual = HealthSample(sample).stateOfMindGroups

        #expect(actual.isEmpty)
    }
}
#endif
