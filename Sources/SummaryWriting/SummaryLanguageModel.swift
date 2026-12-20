import DependencyInjection
import Mockable

/// A language model on the device that writes text: the seam ``_SummaryWriter`` reaches it through.
@Mockable
protocol SummaryLanguageModel: Sendable {
    /// Whether the model can answer on this device now.
    var isAvailable: Bool { get }

    /// The model's answer to `prompt`, written under `instructions`.
    ///
    /// - Parameters:
    ///   - instructions: What the model is told before the prompt.
    ///   - prompt: What it answers.
    /// - Returns: The answer's text alone.
    /// - Throws: `CancellationError` when the task is cancelled; whatever else the model throws
    ///   when it can't answer.
    func respond(instructions: String, prompt: String) async throws -> String
}

extension Container {
    // Unique: each answer opens a session of its own, and the model keeps nothing between them.
    /// The language model the summary writer asks: Apple's on-device model where the device has it.
    static let summaryLanguageModel = Factory { _SummaryLanguageModel() as SummaryLanguageModel }
}
