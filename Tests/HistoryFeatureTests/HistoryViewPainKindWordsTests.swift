import Afluent
import AfluentTesting
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureUnits
import Synchronization
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HistoryFeature

// What the readout and the lines say of the pain logged once the log holds another kind than a
// migraine, and the span the whole history's lines take whichever kind is picked. The pressure
// history is the real one, in memory, holding six hours of the weather's pressure (so the moments
// are hours) and the barometer's last half hour; the clock is a mock at Tuesday, December 15, 2026,
// 3:52 PM UTC. See HistoryViewTests.swift for withMainSerialExecutor and the waits.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewPainKindWordsTests {
    // The kinds logged, at 2:52 PM and 1:52 PM, the filter button tapped, if any, and the readout's
    // line for the entries while no moment is selected.
    @Test(arguments: zip(
        [
            ([PainKind.migraine, .migraine], nil),
            ([.migraine, .headache], nil),
            ([.migraine, .headache], "Headache"),
            ([.migraine, .jointPain(.knees)], "Joint pain")
        ] as [([PainKind], String?)],
        ["Migraines: —", "Pain logged: —", "Headaches: —", "Episodes of joint pain: —"]
    ))
    func withNoMomentSelectedTheReadoutNamesWhatTheFilterShows(logged: ([PainKind], String?), expected: String) async throws {
        let (kinds, picked) = logged
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                for (index, kind) in kinds.enumerated() {
                    try await Container.migraineLogStore().append(MigraineEntry(start: now - Double(index + 1) * 3_600, kind: kind)).execute()
                }
                var actual: [String]?
                var actualSymbols: Int?

                let sut = HistoryView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "momentReadout")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    if let picked {
                        try await sut.inspection.inspect { view in
                            try view.find(button: picked).tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        let readout = try view.find(MomentReadout.self)
                        actual = try readout.findAll(ViewType.Text.self).map { try $0.string() }
                        actualSymbols = readout.findAll(PainMarkSymbol.self).count
                    }
                }

                #expect(actual?.contains(expected) == true)
                #expect(actualSymbols == 0)
            }
        }
    }

    // The kinds logged, at 2:52 PM and 1:52 PM, the filter button tapped, if any, and what the
    // readout and each line's VoiceOver value say of the hour from 11:00 AM, which holds no entry.
    @Test(arguments: zip(
        [
            ([PainKind.migraine, .migraine], nil),
            ([.migraine, .headache], nil),
            ([.migraine, .headache], "Headache"),
            ([.migraine, .jointPain(.knees)], "Joint pain")
        ] as [([PainKind], String?)],
        ["No migraine started", "No pain started", "No headache started", "No joint pain started"]
    ))
    func aSelectedMomentWithNothingInItSaysSoNamingWhatTheFilterShows(logged: ([PainKind], String?), expected: String) async throws {
        let (kinds, picked) = logged
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                for (index, kind) in kinds.enumerated() {
                    try await Container.migraineLogStore().append(MigraineEntry(start: now - Double(index + 1) * 3_600, kind: kind)).execute()
                }
                let elevenThirty = Date(timeIntervalSince1970: 1_797_334_200)
                let expectedEnding = " \(expected)."
                var actual: [String]?
                var actualValues: [String]?
                var actualSymbols: Int?

                let sut = HistoryView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "momentReadout")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    if let picked {
                        try await sut.inspection.inspect { view in
                            try view.find(button: picked).tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        let panel = try view.find(PressureTimelinePanel.self)
                        try panel.actualView().scrub(.drag(elevenThirty))
                    }
                    try await sut.inspection.inspect { view in
                        let readout = try view.find(MomentReadout.self)
                        actual = try readout.findAll(ViewType.Text.self).map { try $0.string() }
                        actualSymbols = readout.findAll(PainMarkSymbol.self).count
                        actualValues = try ["weatherTimeline", "barometerTimeline"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string()
                        }
                    }
                }

                #expect(actual?.contains(expected) == true)
                #expect(actualSymbols == 0)
                #expect(actualValues?.count == 2)
                #expect(actualValues?.allSatisfy { $0.hasSuffix(expectedEnding) } == true)
            }
        }
    }

    // The kinds logged, from 2:52 PM back an hour apart, the filter button tapped, if any, and, once
    // a deletion's read of the log again fails: the readout's line with no moment selected, what
    // the readout and each line's VoiceOver value say with or without a moment, and the list's
    // sentence. The kind picked stays named, as the person was looking at it when the read failed.
    @Test(arguments: zip(
        [
            ([PainKind.migraine, .migraine], nil),
            ([.migraine, .headache, .headache], nil),
            ([.migraine, .headache, .headache], "Headache")
        ] as [([PainKind], String?)],
        [
            ["Migraines: —", "Migraines can't be shown right now.", "Your migraines can't be shown right now. Try again later."],
            ["Pain logged: —", "Your pain log can't be shown right now.", "Your pain log can't be shown right now. Try again later."],
            ["Headaches: —", "Headaches can't be shown right now.", "Your headaches can't be shown right now. Try again later."]
        ]
    ))
    func aLogThatCannotBeReadAgainSaysSoNamingWhatTheFilterShows(logged: ([PainKind], String?), expected: [String]) async throws {
        let (kinds, picked) = logged
        let expectedNoMoment = expected[0]
        let expectedUnknown = expected[1]
        let expectedList = expected[2]
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let entries = kinds.enumerated().map { index, kind in MigraineEntry(start: now - Double(index + 1) * 3_600, kind: kind) }
                // Read as it holds the entries until the test turns the reads to failures.
                let readsFail = Mutex(false)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        let fails = readsFail.withLock { $0 }
                        return DeferredTask<[MigraineEntry]> {
                            if fails { throw MigraineLogError.cannotFetch }
                            return entries.reversed()
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so the screen reads nothing for Health; it takes the removal's delete.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let elevenThirty = Date(timeIntervalSince1970: 1_797_334_200)
                var actualNoMoment: [String]?
                var actualValuesNoMoment: [String]?
                var actualMoment: [String]?
                var actualValuesMoment: [String]?

                let sut = HistoryView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "momentReadout")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    if let picked {
                        try await sut.inspection.inspect { view in
                            try view.find(button: picked).tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "deleteMigraine").button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    readsFail.withLock { $0 = true }
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedList) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualNoMoment = try view.find(MomentReadout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualValuesNoMoment = try ["weatherTimeline", "barometerTimeline"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string()
                        }
                        try view.find(PressureTimelinePanel.self).actualView().scrub(.drag(elevenThirty))
                    }
                    try await sut.inspection.inspect { view in
                        actualMoment = try view.find(MomentReadout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualValuesMoment = try ["weatherTimeline", "barometerTimeline"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string()
                        }
                    }
                }

                #expect(actualNoMoment?.contains(expectedNoMoment) == true)
                #expect(actualValuesNoMoment?.count == 2)
                #expect(actualValuesNoMoment?.allSatisfy { $0.hasSuffix(" \(expectedUnknown)") } == true)
                #expect(actualMoment?.contains(expectedUnknown) == true)
                #expect(actualValuesMoment?.count == 2)
                #expect(actualValuesMoment?.allSatisfy { $0.hasSuffix(" \(expectedUnknown)") } == true)
            }
        }
    }

    // A migraine at 2:52 PM and a headache at 1:52 PM, the filter button tapped, if any, and the
    // headache deleted, which the log removes, and then the read of the log again fails: the words
    // name migraines, the one kind the log still holds, not the headache gone nor pain in general.
    @Test(arguments: [Optional("Headache"), nil])
    func aLogThatCannotBeReadAfterItsLastEntryOfAKindIsDeletedNamesTheKindsLeft(picked: String?) async throws {
        let kinds: [PainKind] = [.migraine, .headache]
        let expectedNoMoment = "Migraines: —"
        let expectedUnknown = "Migraines can't be shown right now."
        let expectedList = "Your migraines can't be shown right now. Try again later."
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let entries = kinds.enumerated().map { index, kind in MigraineEntry(start: now - Double(index + 1) * 3_600, kind: kind) }
                // Read as it holds the entries until the test turns the reads to failures.
                let readsFail = Mutex(false)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        let fails = readsFail.withLock { $0 }
                        return DeferredTask<[MigraineEntry]> {
                            if fails { throw MigraineLogError.cannotFetch }
                            return entries.reversed()
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so the screen reads nothing for Health; it takes the removal's delete.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let elevenThirty = Date(timeIntervalSince1970: 1_797_334_200)
                var actualList: Bool?
                var actualNoMoment: [String]?
                var actualValuesNoMoment: [String]?
                var actualMoment: [String]?
                var actualValuesMoment: [String]?

                let sut = HistoryView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "momentReadout")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    if let picked {
                        try await sut.inspection.inspect { view in
                            try view.find(button: picked).tap()
                        }
                    }
                    // The headache's, the older entry's, the last in the list whichever kind is shown.
                    try await sut.inspection.inspect { view in
                        let buttons = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                        try #require(buttons.last).tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    readsFail.withLock { $0 = true }
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedList) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualList = (try? view.find(text: expectedList)) != nil
                        actualNoMoment = try view.find(MomentReadout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualValuesNoMoment = try ["weatherTimeline", "barometerTimeline"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string()
                        }
                        try view.find(PressureTimelinePanel.self).actualView().scrub(.drag(elevenThirty))
                    }
                    try await sut.inspection.inspect { view in
                        actualMoment = try view.find(MomentReadout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualValuesMoment = try ["weatherTimeline", "barometerTimeline"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).accessibilityValue().string()
                        }
                    }
                }

                #expect(actualList == true)
                #expect(actualNoMoment?.contains(expectedNoMoment) == true)
                #expect(actualValuesNoMoment?.count == 2)
                #expect(actualValuesNoMoment?.allSatisfy { $0.hasSuffix(" \(expectedUnknown)") } == true)
                #expect(actualMoment?.contains(expectedUnknown) == true)
                #expect(actualValuesMoment?.count == 2)
                #expect(actualValuesMoment?.allSatisfy { $0.hasSuffix(" \(expectedUnknown)") } == true)
            }
        }
    }

    // A migraine at 2:52 PM and headaches at 1:52 and 12:52 PM, Headache picked and a headache
    // deleted, and then the read of the log again fails: the buttons stay as the log was last read,
    // so the pick the words name shows, and All kinds then names pain in general.
    @Test func whileTheLogCannotBeReadThePickStaysAndCanBeChanged() async throws {
        let kinds: [PainKind] = [.migraine, .headache, .headache]
        let picked = "Headache"
        let expectedFailed = "Your headaches can't be shown right now. Try again later."
        let expectedChoices = 3
        let expectedNoMoment = "Pain logged: —"
        let expectedList = "Your pain log can't be shown right now. Try again later."
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let entries = kinds.enumerated().map { index, kind in MigraineEntry(start: now - Double(index + 1) * 3_600, kind: kind) }
                // Read as it holds the entries until the test turns the reads to failures.
                let readsFail = Mutex(false)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        let fails = readsFail.withLock { $0 }
                        return DeferredTask<[MigraineEntry]> {
                            if fails { throw MigraineLogError.cannotFetch }
                            return entries.reversed()
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so the screen reads nothing for Health; it takes the removal's delete.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                var actualChoices: Int?
                var actualNoMoment: [String]?

                let sut = HistoryView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "momentReadout")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: picked).tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "deleteMigraine").button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    readsFail.withLock { $0 = true }
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedFailed) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualChoices = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "painKindFilter" }).count
                        try view.find(button: "All kinds").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedList) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualNoMoment = try view.find(MomentReadout.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                #expect(actualChoices == expectedChoices)
                #expect(actualNoMoment?.contains(expectedNoMoment) == true)
            }
        }
    }

    // A migraine ten days before the first reading and a headache an hour ago: over the whole
    // history every line reaches back to the migraine, whichever kind is shown.
    @Test func overTheWholeHistoryEveryLineSpansTheSameTimeWhicheverKindIsShown() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 10 + Double(hour), unit: .celsius),
                            relativeHumidity: 60 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 40 + Double(hour))
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let oldMigraine = now - 10 * 86_400
                try await Container.migraineLogStore().append(MigraineEntry(start: oldMigraine)).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: now - 3_600, kind: .headache)).execute()
                let expectedLines = 5
                let expected = oldMigraine ... now
                var actualAll: [ClosedRange<Date>]?
                var actualMigraine: [ClosedRange<Date>]?
                var actualHeadache: [ClosedRange<Date>]?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                            _ = try view.find(viewWithAccessibilityIdentifier: "painKindFilter")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "All").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let panel = try view.find(PressureTimelinePanel.self)
                            guard try panel.actualView().period == .all else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualAll = try view.findAll(TimelineChart.self).map { try $0.actualView().span.domain }
                        try view.find(button: "Migraine").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualMigraine = try view.findAll(TimelineChart.self).map { try $0.actualView().span.domain }
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualHeadache = try view.findAll(TimelineChart.self).map { try $0.actualView().span.domain }
                    }
                }

                #expect(actualAll == Array(repeating: expected, count: expectedLines))
                #expect(actualMigraine == Array(repeating: expected, count: expectedLines))
                #expect(actualHeadache == Array(repeating: expected, count: expectedLines))
            }
        }
    }
}
