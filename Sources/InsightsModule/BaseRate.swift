/// How often an event came before the person's ordinary days: of those with an answer for it at one
/// of their ordinary hours or more, how many it came before at one of them or more.
public struct BaseRate: Hashable, Sendable {
    /// The ordinary days with an answer for the event.
    public let ordinaryDays: Int
    /// Of ``ordinaryDays``, the ones it came before at some hour.
    public let exposedOrdinaryDays: Int

    /// A rate as given.
    ///
    /// - Parameters:
    ///   - ordinaryDays: The ordinary days with an answer for the event.
    ///   - exposedOrdinaryDays: Of those, the ones it came before at some hour.
    public init(ordinaryDays: Int, exposedOrdinaryDays: Int) {
        self.ordinaryDays = ordinaryDays
        self.exposedOrdinaryDays = exposedOrdinaryDays
    }

    /// The share of the ordinary days it came before, from 0 to 1; 0 with none.
    public var proportion: Double {
        ordinaryDays == 0 ? 0 : Double(exposedOrdinaryDays) / Double(ordinaryDays)
    }
}
