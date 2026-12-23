// Property tests against a naive reference: whatever Health gives back, the service returns the
// other sources' headaches that started within the interval and record one, earliest first. Each
// test is self-contained; see HealthServiceHeadachesTests.swift for the hand-worked cases.

import Afluent
import DependencyInjection
import Foundation
import Generators
import HealthService
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

@Suite("HealthService: properties", .timeLimit(.minutes(1)))
struct HealthServicePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("Headaches read back are the other sources' within the interval, earliest first", .tags(.randomized))
    func headachesReadBackMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let severities = HeadacheSeverity.allCases
            let intervalStart = 1_797_300_000
            let interval = DateInterval(
                start: Date(timeIntervalSince1970: TimeInterval(intervalStart)),
                end: Date(timeIntervalSince1970: TimeInterval(intervalStart + 86_400))
            )
            // Distinct starts, a second apart at least, so the reference's order is the only one.
            let count = generator.integer(in: 0 ... 12)
            let offsets = Array(Set((0 ..< count).map { _ in generator.integer(in: -43_200 ... 129_600) })).sorted()
            var stored: [StoredHeadache] = []
            for offset in offsets {
                let start = Date(timeIntervalSince1970: TimeInterval(intervalStart + offset))
                stored.append(StoredHeadache(
                    start: start,
                    end: start.addingTimeInterval(TimeInterval(generator.integer(in: 0 ... 86_400))),
                    severity: severities[generator.integer(in: 0 ..< severities.count)],
                    isFromThisApp: generator.bernoulli(0.5)
                ))
            }
            generator.shuffle(&stored)
            let storedHeadaches = stored
            let expected = storedHeadaches
                .filter { !$0.isFromThisApp && $0.severity != .notPresent }
                .filter { $0.start >= interval.start && $0.start <= interval.end }
                .sorted { $0.start < $1.start }
                .map { Headache(start: $0.start, end: $0.end, severity: Self.reference($0.severity)) }

            try await withTestContainer {
                Container.healthService.useProduction()
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                let store = MockHealthStore()
                given(store).isHealthDataAvailable.willReturn(true)
                given(store).headaches(in: .any).willReturn(storedHeadaches)
                Container.healthServiceStore.register { store }

                let sut = Container.healthService()
                let actual = try await sut.headaches(in: interval).execute()

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }

    // The reference: every kind the person was asked about (each of the sheet's once it is answered,
    // else each its own status says was), as the store answers it; none for a kind it refuses for
    // want of access; and a kind it fails to read left out and named.
    @Test("The samples read are each asked-about kind's as the store gives them, a failed one named", .tags(.randomized))
    func samplesReadMatchTheReference() async {
        struct Unknown: Error {}
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var stored: [HealthDataType: [HealthSample]] = [:]
            var refused: Set<HealthDataType> = []
            for type in HealthDataType.allCases {
                if generator.bernoulli(0.2) {
                    refused.insert(type)
                }
                stored[type] = (0 ..< generator.integer(in: 0 ... 4)).map { _ in
                    let start = Date(timeIntervalSince1970: TimeInterval(1_797_300_000 + generator.integer(in: 0 ... 100_000)))
                    return HealthSample(start: start, end: start.addingTimeInterval(3_600), value: generator.uniform(in: -10.0 ..< 10_000.0))
                }
            }
            let sheetAnswered = generator.bernoulli(0.5)
            let askedAbout = Set(HealthDataType.allCases.filter { _ in generator.bernoulli(0.7) })
            let failing = Set(HealthDataType.allCases.filter { _ in generator.bernoulli(0.1) })
            let unknownStatus = Set(HealthDataType.allCases.filter { _ in generator.bernoulli(0.1) })
            let storedSamples = stored
            let refusedKinds = refused
            // A kind whose status HealthKit can't give counts as one not asked about.
            let read = HealthDataType.allCases.filter { sheetAnswered || (askedAbout.contains($0) && !unknownStatus.contains($0)) }
            let expected = HealthSamples(
                Dictionary(
                    uniqueKeysWithValues: read.filter { !refusedKinds.contains($0) && !failing.contains($0) }.map { ($0, storedSamples[$0] ?? []) }
                ),
                unreadKinds: failing.intersection(read)
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))

            try await withTestContainer {
                Container.healthService.useProduction()
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                let store = MockHealthStore()
                given(store).isHealthDataAvailable.willReturn(true)
                given(store).featureRequestStatus().willReturn(sheetAnswered ? .unnecessary : .shouldRequest)
                given(store).featureRequestStatus(of: .any).willProduce { type in
                    guard !unknownStatus.contains(type) else { throw HealthServiceError.cannotAuthorize }
                    return askedAbout.contains(type) ? .unnecessary : .shouldRequest
                }
                given(store).medications().willReturn([])
                given(store).samples(of: .any, in: .any).willProduce { type, _ in
                    guard !failing.contains(type) else { throw Unknown() }
                    guard !refusedKinds.contains(type) else { throw HealthServiceError.notAuthorized }
                    return storedSamples[type] ?? []
                }
                Container.healthServiceStore.register { store }

                let sut = Container.healthService()
                let actual = try await sut.healthSamples(in: interval).execute()

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }

    // The reference: the doses logged as taken of the medications shared, as the store gives them,
    // whatever else it gives.
    @Test("The doses read are those taken of the shared medications", .tags(.randomized))
    func dosesReadMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let names = ["propranolol", "topiramate", "ibuprofen", "sumatriptan", "rimegepant"]
            let statuses = StoredMedicationDose.LogStatus.allCases
            let scheduleTypes = MedicationDose.ScheduleType.allCases
            let shared = names.filter { _ in generator.bernoulli(0.5) }
            var stored: [StoredMedicationDose] = []
            for _ in 0 ..< generator.integer(in: 0 ... 20) {
                stored.append(StoredMedicationDose(
                    medication: MedicationConceptIdentifier(names[generator.integer(in: 0 ..< names.count)]),
                    date: Date(timeIntervalSince1970: TimeInterval(1_797_300_000 + generator.integer(in: 0 ... 100_000))),
                    logStatus: statuses[generator.integer(in: 0 ..< statuses.count)],
                    scheduleType: scheduleTypes[generator.integer(in: 0 ..< scheduleTypes.count)]
                ))
            }
            let sharedMedications = shared.map { MedicationConceptIdentifier($0) }
            let storedDoses = stored
            var expected: [MedicationDose] = []
            for dose in storedDoses where dose.logStatus == .taken && sharedMedications.contains(dose.medication) {
                expected.append(MedicationDose(date: dose.date, scheduleType: dose.scheduleType))
            }
            // Not read at all while no medication is shared.
            let expectedDoses: [MedicationDose]? = sharedMedications.isEmpty ? nil : expected
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))

            try await withTestContainer {
                Container.healthService.useProduction()
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                let store = MockHealthStore()
                given(store).isHealthDataAvailable.willReturn(true)
                given(store).featureRequestStatus().willReturn(.shouldRequest)
                given(store).featureRequestStatus(of: .any).willReturn(.shouldRequest)
                given(store).medications().willReturn(sharedMedications)
                given(store).medicationDoses(in: .any).willReturn(storedDoses)
                Container.healthServiceStore.register { store }

                let sut = Container.healthService()
                let actual = try await sut.healthSamples(in: interval).execute().medicationDoses

                #expect(actual == expectedDoses, "seed \(seed)")
            }
        }
    }

    private static func reference(_ severity: HeadacheSeverity) -> MigraineEntry.Severity? {
        [.mild: .mild, .moderate: .moderate, .severe: .severe][severity]
    }
}
