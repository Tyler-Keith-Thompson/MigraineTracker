#if canImport(AppIntents)
    import AppIntents
    import DependencyInjection
    import Foundation
    import IntentSupport

    /// Logs pain without opening the app: of the kind said, or else the person's main kind, starting now
    /// unless an earlier start is given.
    ///
    /// It runs on a locked device, so the person can log at once. There it says nothing of the log: it
    /// asks no question about a repeat, answers for one as for any other entry, and names the main kind
    /// only when the person said it. Until the device is first unlocked after it starts, nothing can be
    /// saved, and the intent fails saying so.
    public struct LogPainIntent: AppIntent {
        public static let title: LocalizedStringResource = "Log Pain"
        public static let description = IntentDescription("Logs a migraine or other pain in Headfront, now or from an earlier start.")
        public static let supportedModes: IntentModes = .background
        public static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

        /// The kind of pain, or `nil` for the person's main kind.
        @Parameter(title: "Kind", description: "The kind of pain. Your main kind when left empty.")
        public var kind: FixedPainKind?

        /// A kind the person named, which counts over ``kind``.
        @Parameter(title: "Pain You Named", description: "A kind of pain you have logged under your own name. Used instead of Kind.")
        public var named: NamedPain?

        /// When the pain started, or `nil` for now.
        @Parameter(title: "Started", description: "When it started. Now when left empty, and never later than now.")
        public var start: Date?

        public static var parameterSummary: some ParameterSummary {
            Summary("Log \(\.$kind)") {
                \.$named
                \.$start
            }
        }

        @Injected(Container.intentGate) private var gate: IntentGate
        // Resolved each time it is read, only past the gate, so never over the log in memory.
        @Injected(Container.painLogger) private var logger: PainLogger

        /// Makes the intent, for the main kind starting now.
        public init() {}

        /// Logs the pain, asking first when the device is unlocked and it probably repeats an entry.
        public func perform() async throws -> some IntentResult & ProvidesDialog {
            try await gate.waitUntilOpen()
            do {
                let sentence = try await logger.log(
                    named?.kind ?? kind?.kind,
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
