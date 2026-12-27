#if canImport(AppIntents)
    import AppIntents
    import DependencyInjection
    import Foundation
    import IntentSupport

    // Apart from LogPainIntent, as Siri asks only for a parameter that must be given, and a phrase can't
    // hold a time: asking for the start there would put a question between the person and every log.
    /// Logs pain that started earlier, asking when.
    ///
    /// It runs on a locked device, where it says as little of the log as ``LogPainIntent`` does.
    public struct LogEarlierPainIntent: AppIntent {
        public static let title: LocalizedStringResource = "Log Earlier Pain"
        public static let description = IntentDescription("Logs a migraine or other pain that started earlier, asking when it started.")
        public static let supportedModes: IntentModes = .background
        public static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

        /// The kind of pain, or `nil` for the person's main kind.
        @Parameter(title: "Kind", description: "The kind of pain. Your main kind when left empty.")
        public var kind: FixedPainKind?

        /// When the pain started.
        @Parameter(title: "Started", description: "When it started, never later than now.", requestValueDialog: "When did it start?")
        public var start: Date

        public static var parameterSummary: some ParameterSummary {
            Summary("Log \(\.$kind) that started \(\.$start)")
        }

        @Injected(Container.intentGate) private var gate: IntentGate
        // Resolved each time it is read, only past the gate, so never over the log in memory.
        @Injected(Container.painLogger) private var logger: PainLogger

        /// Makes the intent, for the main kind.
        public init() {}

        /// Logs the pain, asking first when the device is unlocked and it probably repeats an entry.
        public func perform() async throws -> some IntentResult & ProvidesDialog {
            try await gate.waitUntilOpen()
            do {
                let sentence = try await logger.log(
                    kind?.kind,
                    startingAt: start,
                    locale: .autoupdatingCurrent,
                    calendar: .autoupdatingCurrent
                ) {
                    try await requestConfirmation(actionName: .log, dialog: "\(PainLogger.repeatQuestion)")
                }
                return .result(dialog: "\(sentence)")
            } catch PainLogger.Failure.startStillToCome {
                throw $start.needsValueError("\(PainLogger.Failure.startStillToCome.sentence)")
            }
        }
    }
#endif
