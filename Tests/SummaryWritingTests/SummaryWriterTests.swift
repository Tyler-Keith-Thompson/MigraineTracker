// The production writer over a mocked language model: the model's words when they keep every fact,
// the template whenever the model isn't there, fails, is cancelled or changes a fact. Each test is
// self-contained.

import DependencyInjection
import Mockable
import Testing
@testable import SummaryWriting

@Suite("SummaryWriter: the model's words or the template's", .timeLimit(.minutes(1)))
struct SummaryWriterTests {
    // With no model on the device the template writes the summary, and the model is never asked.
    @Test func withoutTheModelTheTemplateWritesItAndTheModelIsNeverAsked() async {
        await withTestContainer {
            let model = MockSummaryLanguageModel()
            given(model).isAvailable.willReturn(false)
            given(model).respond(instructions: .any, prompt: .any).willReturn("Both times the pressure fell about 0.12 inHg.")
            Container.summaryLanguageModel.register { model }
            Container.summaryWriter.useProduction()
            let draft = SummaryDraft(
                facts: ["The pressure fell about 0.12 inHg."], template: "Around both your migraines, the pressure fell about 0.12 inHg."
            )
            let expected = "Around both your migraines, the pressure fell about 0.12 inHg."
            let sut = Container.summaryWriter()

            let actual = await sut.write(draft)

            #expect(actual == expected)
            verify(model).respond(instructions: .any, prompt: .any).called(.never)
        }
    }

    // The model's words keep every number, unit and date in order: they stand, asked once with the
    // writer's instructions and a prompt holding each fact and the template.
    @Test func wordsKeepingEveryFactStand() async {
        await withTestContainer {
            let model = MockSummaryLanguageModel()
            given(model).isAvailable.willReturn(true)
            given(model).respond(instructions: .any, prompt: .any).willReturn("Both times, the pressure dropped about 0.12 inHg over 12 hours.")
            Container.summaryLanguageModel.register { model }
            Container.summaryWriter.useProduction()
            let draft = SummaryDraft(
                facts: ["The pressure fell about 0.12 inHg over 12 hours."],
                template: "Around both your migraines, the pressure fell about 0.12 inHg over 12 hours."
            )
            let expectedPrompt = """
                Facts:
                - The pressure fell about 0.12 inHg over 12 hours.

                A plain version, to rewrite more naturally:
                Around both your migraines, the pressure fell about 0.12 inHg over 12 hours.
                """
            let expected = "Both times, the pressure dropped about 0.12 inHg over 12 hours."
            let sut = Container.summaryWriter()

            let actual = await sut.write(draft)

            #expect(actual == expected)
            verify(model).respond(instructions: .value(_SummaryWriter.instructions), prompt: .value(expectedPrompt)).called(.once)
        }
    }

    // The model's words change a number: the template writes the summary.
    @Test func wordsChangingAFactGiveWayToTheTemplate() async {
        await withTestContainer {
            let model = MockSummaryLanguageModel()
            given(model).isAvailable.willReturn(true)
            given(model).respond(instructions: .any, prompt: .any).willReturn("Both times, the pressure dropped about 0.21 inHg over 12 hours.")
            Container.summaryLanguageModel.register { model }
            Container.summaryWriter.useProduction()
            let draft = SummaryDraft(facts: [], template: "Around both your migraines, the pressure fell about 0.12 inHg over 12 hours.")
            let expected = "Around both your migraines, the pressure fell about 0.12 inHg over 12 hours."
            let sut = Container.summaryWriter()

            let actual = await sut.write(draft)

            #expect(actual == expected)
        }
    }

    // The model fails, or its task is cancelled: the template writes the summary.
    @Test(arguments: [false, true])
    func aFailedOrCancelledAnswerGivesWayToTheTemplate(cancelled: Bool) async {
        await withTestContainer {
            let model = MockSummaryLanguageModel()
            given(model).isAvailable.willReturn(true)
            let error: any Error = cancelled ? CancellationError() : ModelFailed()
            given(model).respond(instructions: .any, prompt: .any).willThrow(error)
            Container.summaryLanguageModel.register { model }
            Container.summaryWriter.useProduction()
            let draft = SummaryDraft(facts: [], template: "Around your migraine, the humidity rose about 12 points over 3 hours.")
            let expected = "Around your migraine, the humidity rose about 12 points over 3 hours."
            let sut = Container.summaryWriter()

            let actual = await sut.write(draft)

            #expect(actual == expected)
            verify(model).respond(instructions: .any, prompt: .any).called(.once)
        }
    }
}

/// A failure of the model's own.
private struct ModelFailed: Error {}
