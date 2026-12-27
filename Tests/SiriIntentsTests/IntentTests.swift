#if canImport(AppIntents)
    import Afluent
    import AppIntents
    import BarometerService
    import Clocks
    import DependencyInjection
    import Foundation
    import HealthService
    import HistoryBackfill
    import IntentSupport
    import MigraineLog
    import MigraineLogging
    import MigrainePrediction
    import MigraineRiskService
    import Mockable
    import PressureHistory
    import PressureUnits
    import Testing
    import WeatherHistory
    @testable import SiriIntents

    // The intents themselves, performed as the system performs them but without Siri.
    @Suite(.timeLimit(.minutes(1)))
    struct IntentTests {
        // The log and the pressure answer on a locked device; the risk, which is health data, doesn't.
        @Test func onlyTheRiskNeedsTheDeviceUnlockedAndNoIntentOpensTheApp() {
            #expect(LogPainIntent.authenticationPolicy == .alwaysAllowed)
            #expect(LogEarlierPainIntent.authenticationPolicy == .alwaysAllowed)
            #expect(PressureIntent.authenticationPolicy == .alwaysAllowed)
            #expect(RiskIntent.authenticationPolicy == .requiresAuthentication)
            #expect(LogPainIntent.supportedModes == .background)
            #expect(LogEarlierPainIntent.supportedModes == .background)
            #expect(PressureIntent.supportedModes == .background)
            #expect(RiskIntent.supportedModes == .background)
        }

        /// What waits at the gate: each intent, and the query for the kinds the person named.
        enum Waiting: CaseIterable, Sendable {
            case logPain, logEarlierPain, risk, pressure, namedPain

            /// Runs it as the system does.
            func run() async throws {
                switch self {
                case .logPain:
                    _ = try await LogPainIntent().perform()
                case .logEarlierPain:
                    let intent = LogEarlierPainIntent()
                    intent.start = Date(timeIntervalSince1970: 1_797_435_000)
                    _ = try await intent.perform()
                case .risk:
                    _ = try await RiskIntent().perform()
                case .pressure:
                    _ = try await PressureIntent().perform()
                case .namedPain:
                    _ = try await NamedPainQuery().suggestedEntities()
                }
            }
        }

        // The app's launch and an intent race: whatever is registered by the time the gate opens is what
        // the intent uses, though the intent began before it. Its turns on the serial executor come before
        // anything is registered, so one that didn't wait would find no store and stop the process.
        @Test(arguments: Waiting.allCases)
        func anIntentStartedBeforeTheStoresAreRegisteredUsesThoseRegistered(waiting: Waiting) async throws {
            try await withTestContainer {
                Container.intentGate.useProduction()
                let executor: QueueExecutor = .queue(label: "anIntentStartedBeforeTheStoresAreRegistered")

                let performing = Task(executorPreference: executor) { try await waiting.run() }
                for _ in 0 ..< 100 {
                    await Task(executorPreference: executor) {}.value
                }
                let now = Date(timeIntervalSince1970: 1_797_435_840)
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.backPain)
                Container.mainPainKindPreference.register { mainKind }
                let unit = MockPressureUnitPreference()
                given(unit).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unit }
                let log = MockMigraineLogStore()
                given(log)
                    .entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { log }
                let history = MockPressureHistoryStore()
                given(history).readings(in: .any).willProduce { _ in
                    DeferredTask {
                        [PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now, source: .weather)]
                    }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { history }
                let riskService = MockMigraineRiskService()
                given(riskService).assessment().willProduce {
                    DeferredTask { RiskAssessments<PainKind.Category>.unavailable }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                Container.weatherFill.register { MockWeatherFill() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.healthService.register { MockHealthService() }
                let lock = MockDeviceLock()
                given(lock).isLocked().willReturn(false)
                Container.deviceLock.register { lock }
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.healthWriteQueue.useProduction()
                Container.siriLogQueue.useProduction()
                Container.siriIntentsClock.register { AnyClock(TestClock()) }
                Container.painLogger.useProduction()
                Container.riskAnswer.useProduction()
                Container.pressureAnswer.useProduction()
                Container.currentHourWeather.useProduction()
                Container.namedPainFinder.useProduction()
                Container.intentGate().open()
                try await performing.value

                switch waiting {
                case .logPain, .logEarlierPain: verify(log).append(.any).called(.once)
                case .risk: verify(riskService).assessment().called(.once)
                case .pressure: verify(history).readings(in: .any).called(.once)
                case .namedPain: verify(log).entries(in: .any).called(.once)
                }
            }
        }

        @Test func aKindThePersonNamedCountsOverAFixedOneAndTheStartIsKept() async throws {
            try await withTestContainer {
                Container.intentGate.useProduction()
                let now = Date(timeIntervalSince1970: 1_797_435_840)
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.mainPainKindPreference.register { MockMainPainKindPreference() }
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.healthWriteQueue.useProduction()
                Container.healthService.register { MockHealthService() }
                Container.siriIntentsClock.register { AnyClock(TestClock()) }
                Container.painLogger.useProduction()
                Container.siriLogQueue.useProduction()
                let lock = MockDeviceLock()
                given(lock).isLocked().willReturn(false)
                Container.deviceLock.register { lock }
                Container.migraineLogStore.useProduction()
                Container.intentGate().open()
                let name = try PainName("Sinus pain")
                let intent = LogPainIntent()
                intent.kind = .migraine
                intent.named = NamedPain(name)
                intent.start = now.addingTimeInterval(-3_600)
                let earlier = LogEarlierPainIntent()
                earlier.kind = .backPain
                earlier.start = now.addingTimeInterval(-7_200)

                _ = try await intent.perform()
                _ = try await earlier.perform()

                let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actual = entries.sorted { $0.start < $1.start }
                #expect(actual.map(\.kind) == [.backPain, .other(name: name)])
                #expect(actual.map(\.start) == [now.addingTimeInterval(-7_200), now.addingTimeInterval(-3_600)])
            }
        }

        @Test func anIntentCancelledAtTheGateEnds() async throws {
            await withTestContainer {
                Container.intentGate.useProduction()

                let performing = Task { _ = try await PressureIntent().perform() }
                performing.cancel()

                await #expect(throws: CancellationError.self) { try await performing.value }
            }
        }
    }
#endif
