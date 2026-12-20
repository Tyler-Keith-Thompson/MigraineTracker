import DependencyInjection
import Logging

// Rejected: asking for one sentence per fact (the template already reads that way).
/// The summary writer over a ``SummaryLanguageModel``, falling back to the template when the model
/// isn't available, fails, is cancelled, or its words don't keep the facts.
struct _SummaryWriter: SummaryWriter {
    private static let logger = Logger(label: "SummaryWriting._SummaryWriter")

    /// What the model is told before every summary.
    static let instructions = """
        You rewrite short weather summaries for a person who logs migraines, in plain, warm English \
        that is easy to read. Use only the facts given, in the order given. Keep every number, unit \
        and date exactly as written, each beside the same word. Add no facts, advice, causes or \
        explanations. Say that things came before or around the episodes, never that they caused \
        them. Never mention auras. Write at most four short sentences.
        """

    @ConstructorInjected(Container.summaryLanguageModel) private var model: SummaryLanguageModel

    func write(_ draft: SummaryDraft) async -> String {
        guard model.isAvailable else {
            Self.logger.debug("The on-device model isn't available, so the template writes the summary")
            return draft.template
        }
        do {
            let words = try await model.respond(instructions: Self.instructions, prompt: Self.prompt(for: draft))
            guard draft.accepts(words) else {
                Self.logger.notice("The model's summary changed a fact, so the template writes it")
                return draft.template
            }
            return words
        } catch is CancellationError {
            // Cancellation is not a failure: the screen went away.
            Self.logger.debug("The summary was cancelled, so the template stands")
            return draft.template
        } catch {
            // The facts stay out of the log: they are the person's health data.
            Self.logger.notice("The model couldn't write the summary, so the template does: \(String(describing: type(of: error)))")
            return draft.template
        }
    }

    /// The facts and the template, as the model reads them.
    static func prompt(for draft: SummaryDraft) -> String {
        """
        Facts:
        \(draft.facts.map { "- \($0)" }.joined(separator: "\n"))

        A plain version, to rewrite more naturally:
        \(draft.template)
        """
    }
}
