#if canImport(AppIntents)
    import AppIntents
    import DependencyInjection
    import Foundation
    import IntentSupport

    /// Says the risk of the person's main kind of pain over the next 24 hours, without opening the app.
    ///
    /// The device must be unlocked: the risk is worked out from the person's log and health, and names the
    /// kind of pain they have.
    public struct RiskIntent: AppIntent {
        public static let title: LocalizedStringResource = "Get Pain Risk"
        public static let description = IntentDescription("Says how likely your main kind of pain is over the next 24 hours, and why.")
        public static let supportedModes: IntentModes = .background
        public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

        @Injected(Container.intentGate) private var gate: IntentGate
        // Resolved each time it is read, only past the gate, so never over the stores in memory.
        @Injected(Container.riskAnswer) private var answer: RiskAnswer

        /// Makes the intent.
        public init() {}

        /// Answers with the risk.
        public func perform() async throws -> some IntentResult & ProvidesDialog {
            try await gate.waitUntilOpen()
            let sentence = try await answer.sentence(locale: .autoupdatingCurrent)
            return .result(dialog: "\(sentence)")
        }
    }
#endif
