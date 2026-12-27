#if canImport(AppIntents)
    import AppIntents
    import DependencyInjection
    import Foundation
    import IntentSupport

    /// Says the air pressure the iPhone sent last and its trend, without opening the app.
    ///
    /// It runs on a locked watch, as the weather says nothing of the person's health.
    public struct PressureIntent: AppIntent {
        public static let title: LocalizedStringResource = "Get Air Pressure"
        public static let description = IntentDescription("Says the air pressure and whether it is rising or falling.")
        public static let supportedModes: IntentModes = .background
        public static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

        @Injected(Container.intentGate) private var gate: IntentGate
        // Resolved each time it is read, only past the gate, so never over the store in memory.
        @Injected(Container.pressureAnswer) private var answer: PressureAnswer

        /// Makes the intent.
        public init() {}

        /// Answers with the pressure.
        public func perform() async throws -> some IntentResult & ProvidesDialog {
            try await gate.waitUntilOpen()
            let sentence = try await answer.sentence(locale: .autoupdatingCurrent)
            return .result(dialog: "\(sentence)")
        }
    }
#endif
