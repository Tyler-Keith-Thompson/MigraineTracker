#if canImport(AppIntents)
    import Afluent
    import DependencyInjection
    import Foundation
    import MigraineLog
    import Mockable
    import Testing
    @testable import SiriIntents

    // The kinds the person named, offered from the real log in memory, and turned back into kinds.
    @Suite(.timeLimit(.minutes(1)))
    struct NamedPainTests {
        @Test func eachNameLoggedIsOfferedOnceHoweverItWasSpelled() async throws {
            try await withTestContainer {
                Container.intentGate.useProduction()
                Container.namedPainFinder.useProduction()
                Container.migraineLogStore.useProduction()
                let log = Container.migraineLogStore()
                let start = Date(timeIntervalSince1970: 1_797_435_840)
                try await log.append(MigraineEntry(start: start)).execute()
                try await log.append(MigraineEntry(start: start, kind: .other(name: try PainName("Sinus pain")))).execute()
                try await log.append(MigraineEntry(start: start, kind: .other(name: try PainName("sinus pain")))).execute()
                try await log.append(MigraineEntry(start: start, kind: .other(name: try PainName("Cramps")))).execute()
                Container.intentGate().open()

                let actual = try await NamedPainQuery().suggestedEntities().map { $0.id.lowercased() }

                #expect(actual == ["cramps", "sinus pain"])
            }
        }

        // As before the device is first unlocked: no names would say there are none.
        @Test func aLogThatCannotBeReadIsThrownRatherThanOfferingNoNames() async throws {
            await withTestContainer {
                Container.intentGate.useProduction()
                Container.namedPainFinder.useProduction()
                let log = MockMigraineLogStore()
                given(log).entries(in: .any).willProduce { _ in
                    DeferredTask { throw MigraineLogError.dataKeyUnavailable }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { log }
                Container.intentGate().open()

                await #expect(throws: MigraineLogError.dataKeyUnavailable) { try await NamedPainQuery().suggestedEntities() }
            }
        }

        // With no log registered at all: a saved shortcut names its kind before the log can be read.
        @Test func anIdentifierIsItsNameWithoutReadingTheLog() async throws {
            let actual = try await NamedPainQuery().entities(for: ["Sinus pain", "  "])

            #expect(actual.map(\.id) == ["Sinus pain"])
            #expect(actual.first?.kind == .other(name: try PainName("Sinus pain")))
        }

        @Test func eachFixedKindIsTheLogsKindUnderItsOwnTitle() {
            let expected: [PainKind] = [.migraine, .headache, .jointPain(nil), .backPain]

            let actual = FixedPainKind.allCases.map(\.kind)
            let titles = FixedPainKind.allCases.map { FixedPainKind.caseDisplayRepresentations[$0].map { String(localized: $0.title) } }

            #expect(actual == expected)
            #expect(titles == expected.map(\.title))
        }
    }
#endif
