import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Testing
@testable import MigraineRiskService

// The No answers in the store in memory, sealed beside the models, resolved through its factory.
@Suite(.timeLimit(.minutes(1)))
struct MigraineModelStoreNegativeAnswerTests {
    @Test func aStoreHoldsNoAnswerAtFirstAndThenEachHourOnceInOrder() async throws {
        try await withTestContainer {
            Container.migraineModelStore.useProduction()
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let five = Date(timeIntervalSince1970: 1_797_379_200 + 5 * 3_600)
            let expected = [PainKind.migraine.category: [two, five], PainKind.backPain.category: [two]]
            let sut = Container.migraineModelStore()

            let actualFirst = try await sut.negativeAnswers().execute()
            try await sut.keepNegativeAnswer(at: five, of: PainKind.migraine.category).execute()
            try await sut.keepNegativeAnswer(at: two, of: PainKind.migraine.category).execute()
            try await sut.keepNegativeAnswer(at: two, of: PainKind.migraine.category).execute()
            try await sut.keepNegativeAnswer(at: two, of: PainKind.backPain.category).execute()
            let actual = try await sut.negativeAnswers().execute()

            #expect(actualFirst.isEmpty)
            #expect(actual == expected)
        }
    }

    // A model fitted again, or a hunch told of, mustn't forget an answer, nor an answer the models.
    @Test func keepingModelsOrHunchAlertsKeepsTheAnswersAndAnAnswerKeepsTheModels() async throws {
        try await withTestContainer {
            Container.migraineModelStore.useProduction()
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let expectedModels = [
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]
            let expectedAnswers = [PainKind.migraine.category: [two]]
            let sut = Container.migraineModelStore()

            try await sut.keepNegativeAnswer(at: two, of: PainKind.migraine.category).execute()
            try await sut.keep(expectedModels).execute()
            try await sut.keepHunchAlerts([:]).execute()
            let actualAnswers = try await sut.negativeAnswers().execute()
            let actualModels = try await sut.models().execute()

            #expect(actualAnswers == expectedAnswers)
            #expect(actualModels == expectedModels)
        }
    }

    @Test func aFileWithoutAnswersReadsAsNone() throws {
        let json = Data(#"{"models":[]}"#.utf8)

        let actual = try JSONDecoder().decode(StoredMigraineModels.self, from: json)

        #expect(actual.negativeAnswers.isEmpty)
    }

    @Test func answersReadBackAsWritten() throws {
        let expected = StoredMigraineModels([:], negativeAnswers: [
            PainKind.migraine.category: [Date(timeIntervalSince1970: 1_797_379_200)],
            PainKind.jointPain(nil).category: [Date(timeIntervalSince1970: 1_797_300_000)]
        ])

        let actual = try JSONDecoder().decode(StoredMigraineModels.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }
}
