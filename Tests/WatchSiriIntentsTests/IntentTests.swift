#if canImport(AppIntents)
    import Afluent
    import AppIntents
    import Clocks
    import DependencyInjection
    import Foundation
    import IntentSupport
    import MigraineLog
    import Mockable
    import Testing
    import WatchTransfer
    @testable import WatchSiriIntents

    // The intents themselves, performed as the system performs them but without Siri.
    @Suite(.timeLimit(.minutes(1)))
    struct IntentTests {
        @Test func onlyThePressureAnswersOnALockedWatchAndNoIntentOpensTheApp() {
            #expect(LogPainIntent.authenticationPolicy == .requiresAuthentication)
            #expect(RiskIntent.authenticationPolicy == .requiresAuthentication)
            #expect(PressureIntent.authenticationPolicy == .alwaysAllowed)
            #expect(LogPainIntent.supportedModes == .background)
            #expect(RiskIntent.supportedModes == .background)
            #expect(PressureIntent.supportedModes == .background)
        }

        /// What waits at the gate.
        enum Waiting: CaseIterable, Sendable {
            case logPain, risk, pressure

            /// Runs it as the system does.
            func run() async throws {
                switch self {
                case .logPain: _ = try await LogPainIntent().perform()
                case .risk: _ = try await RiskIntent().perform()
                case .pressure: _ = try await PressureIntent().perform()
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_840))
                Container.migraineLogClock.register { wallClock }
                let reports = MockPressureReportStore()
                given(reports).newest().willProduce { DeferredTask { PressureReport?.none }.eraseToAnyUnitOfWork() }
                Container.pressureReportStore.register { reports }
                let log = MockMigraineLogStore()
                given(log)
                    .entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { log }
                let session = MockWatchSession()
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                Container.pressureReportReceiver.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.siriLogQueue.useProduction()
                Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
                Container.painLogger.useProduction()
                Container.riskAnswer.useProduction()
                Container.pressureAnswer.useProduction()
                Container.intentGate().open()
                try await performing.value

                verify(reports).newest().called(.once)
                verify(log).append(.any).called(waiting == .logPain ? .once : .never)
            }
        }

        @Test(arguments: [
            (FixedPainKind.migraine, PainKind.migraine), (.headache, .headache), (.jointPain, .jointPain(nil)), (.backPain, .backPain)
        ])
        func theKindSaidIsLogged(said: FixedPainKind, expected: PainKind) async throws {
            try await withTestContainer {
                Container.intentGate.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_840))
                Container.migraineLogClock.register { wallClock }
                Container.pressureReportStore.useProduction()
                Container.migraineLogStore.useProduction()
                let session = MockWatchSession()
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                Container.pressureReportReceiver.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.siriLogQueue.useProduction()
                Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
                Container.painLogger.useProduction()
                Container.intentGate().open()
                let sut = LogPainIntent()
                sut.kind = said

                _ = try await sut.perform()

                let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                #expect(actual.map(\.kind) == [expected])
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
