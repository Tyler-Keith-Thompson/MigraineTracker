#if canImport(AppIntents)
    import AppIntents
    import DependencyInjection
    import Foundation
    import IntentSupport

    /// Logs pain on the watch without opening the app: of the kind said, or else the person's main kind,
    /// starting now.
    ///
    /// The watch must be unlocked, as the question about a repeat and the answer tell what the log holds.
    /// The iPhone's runs while locked and leaves both out; a watch on the wrist is unlocked already.
    public struct LogPainIntent: AppIntent {
        public static let title: LocalizedStringResource = "Log Pain"
        public static let description = IntentDescription("Logs a migraine or other pain in Headfront, starting now.")
        public static let supportedModes: IntentModes = .background
        public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

        /// The kind of pain, or `nil` for the person's main kind.
        @Parameter(title: "Kind", description: "The kind of pain. Your main kind when left empty.")
        public var kind: FixedPainKind?

        public static var parameterSummary: some ParameterSummary {
            Summary("Log \(\.$kind)")
        }

        @Injected(Container.intentGate) private var gate: IntentGate
        // Resolved each time it is read, only past the gate, so never over the stores in memory.
        @Injected(Container.painLogger) private var logger: PainLogger

        /// Makes the intent, for the main kind.
        public init() {}

        /// Logs the pain, asking first when it probably repeats an entry.
        public func perform() async throws -> some IntentResult & ProvidesDialog {
            try await gate.waitUntilOpen()
            let sentence = try await logger.log(kind?.kind, locale: .autoupdatingCurrent, calendar: .autoupdatingCurrent) { question in
                try await requestConfirmation(actionName: .log, dialog: "\(question)")
            }
            return .result(dialog: "\(sentence)")
        }
    }
#endif
