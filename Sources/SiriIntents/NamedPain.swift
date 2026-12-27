#if canImport(AppIntents)
    import AppIntents
    import DependencyInjection
    import IntentSupport
    import MigraineLog

    /// A kind of pain the person has logged under a name of their own, as Siri and Shortcuts offer it.
    public struct NamedPain: AppEntity {
        public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pain You Named"
        public static let defaultQuery = NamedPainQuery()

        /// The name, as the person wrote it.
        public let id: String

        public var displayRepresentation: DisplayRepresentation {
            DisplayRepresentation(title: "\(id)")
        }

        init(_ name: PainName) {
            id = name.description
        }

        /// The log's kind, or `nil` when ``id`` is no name the log takes.
        var kind: PainKind? {
            (try? PainName(id)).map(PainKind.other(name:))
        }
    }

    /// Finds the kinds of pain logged under names of the person's own.
    public struct NamedPainQuery: EntityQuery {
        @Injected(Container.intentGate) private var gate: IntentGate
        // Resolved each time it is read, only past the gate, so never over the log in memory.
        @Injected(Container.namedPainFinder) private var finder: NamedPainFinder

        /// Makes the query.
        public init() {}

        // Made from the names alone, so a saved shortcut keeps working before the device is first
        // unlocked, when the log can't be read, up to the save that then says it failed, and after
        // the last entry under the name is deleted.
        /// The kinds of pain named by `identifiers`; one that is no name is left out.
        public func entities(for identifiers: [String]) async throws -> [NamedPain] {
            identifiers.compactMap { try? NamedPain(PainName($0)) }
        }

        // A log that can't be read throws rather than offering none: the app has the system refresh the
        // names at each launch, one before the device is first unlocked too, and no names would tell it
        // that there are none. What the system does with a refresh that fails isn't documented, and
        // whether it keeps the names it had hasn't been checked on a device.
        /// The kinds of pain to offer: every one the log holds under a name of the person's own.
        ///
        /// - Throws: A ``/MigraineLog/MigraineLogError`` when the log can't be read.
        public func suggestedEntities() async throws -> [NamedPain] {
            try await gate.waitUntilOpen()
            return try await finder.names().map(NamedPain.init)
        }
    }
#endif
