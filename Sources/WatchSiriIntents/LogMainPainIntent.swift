#if canImport(AppIntents)
    import Afluent
    import AppIntents
    import Clocks
    import DependencyInjection
    import IntentSupport
    import WatchTransfer

    // Apart from LogPainIntent, which asks about a repeat and answers in words: a widget's button does
    // neither. No parameter, as the system writes an intent's to its own log and keeps them, and the kind of
    // pain is health data: it is read from the report the button was drawn from.
    /// Logs the person's main kind of pain, starting now, when they tap the button in the Smart Stack,
    /// without opening the app. It logs nothing that would probably repeat an entry.
    ///
    /// It returns once what the button shows next is kept: the entry, the one it would have repeated, or
    /// that it wasn't saved.
    public struct LogMainPainIntent: AppIntent {
        public static let title: LocalizedStringResource = "Log Main Kind of Pain"
        public static let description = IntentDescription("Logs your main kind of pain in Headfront, starting now.")
        public static let supportedModes: IntentModes = .background
        public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
        /// Siri and Shortcuts offer ``LogPainIntent``, which does this and more.
        public static let isDiscoverable = false

        // A widget's button runs its intent in the widget's own process unless told otherwise, which can't
        // open the watch's log. The system starts the app in the background for it.
        /// The watch app's process alone.
        @available(anyAppleOS 27.0, *)
        public static var allowedExecutionTargets: IntentExecutionTargets { .main }

        // The app opens the gate as it launches, before it could be suspended. In any other process
        // nothing ever does.
        /// How long the gate is waited for before the intent fails.
        static let gateLimit = Duration.seconds(10)

        @Injected(Container.intentGate) private var gate: IntentGate
        @Injected(Container.watchSiriIntentsClock) private var clock: AnyClock<Duration>
        // Resolved each time they are read, only past the gate, so never over the stores in memory.
        @Injected(Container.painLogger) private var logger: PainLogger
        @Injected(Container.recentLogKeeper) private var keeper: RecentLogKeeper

        /// Makes the intent.
        public init() {}

        /// Logs the pain, unless it probably repeats an entry.
        public func perform() async throws -> some IntentResult {
            let gate = gate
            try await DeferredTask { try await gate.waitUntilOpen() }.timeout(Self.gateLimit, clock: clock).execute()
            let keeper = keeper
            // What an earlier launch logged, which the entry may repeat: the watch's log drops an entry once
            // the iPhone has it.
            await keeper.waitUntilNewestKept()
            try await logger.logMainKindUnlessRepeated()
            // The system draws the button again as soon as this returns, and may then suspend the app.
            await keeper.waitUntilNewestKept()
            return .result()
        }
    }
#endif
