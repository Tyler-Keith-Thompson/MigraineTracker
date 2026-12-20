#if canImport(FoundationModels)
import FoundationModels

// The on-device model, never a server: the facts are about the person's health. Guided generation
// rather than free text, so the answer is the sentences alone, with no preamble to strip. Greedy
// sampling, so the same facts give the same words. Rejected: a server model (the facts would leave
// the device).
/// Apple's on-device language model.
struct _SummaryLanguageModel: SummaryLanguageModel {
    var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability {
            return true
        }
        return false
    }

    func respond(instructions: String, prompt: String) async throws -> String {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(
            to: prompt,
            generating: WrittenSummary.self,
            options: GenerationOptions(samplingMode: .greedy)
        )
        return response.content.sentences
    }
}

/// The model's answer: the summary's sentences.
@Generable
struct WrittenSummary {
    /// The summary's sentences.
    @Guide(description: "The summary in at most four short, plain sentences, keeping every number, unit and date as given, in the order given")
    let sentences: String
}
#else
/// Where no on-device model exists: never available.
struct _SummaryLanguageModel: SummaryLanguageModel {
    var isAvailable: Bool {
        false
    }

    func respond(instructions: String, prompt: String) async throws -> String {
        throw ModelUnavailable()
    }
}

/// No language model exists on this platform.
struct ModelUnavailable: Error {}
#endif
