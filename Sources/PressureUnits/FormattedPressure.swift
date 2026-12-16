/// A pressure written out for a screen: its digits, its unit's symbol, and the words VoiceOver
/// says for both.
public struct FormattedPressure: Hashable, Sendable {
    /// The pressure's digits, rounded and without grouping separators: "29.92", "1013".
    public let digits: String
    /// The unit's symbol: "inHg", "hPa".
    public let symbol: String
    /// The pressure and its unit in words: "29.92 inches of mercury".
    public let spoken: String

    /// A pressure written as `digits`, `symbol` and `spoken`.
    ///
    /// - Parameters:
    ///   - digits: The pressure's digits.
    ///   - symbol: The unit's symbol.
    ///   - spoken: The pressure and its unit in words.
    public init(digits: String, symbol: String, spoken: String) {
        self.digits = digits
        self.symbol = symbol
        self.spoken = spoken
    }
}
