// The watch asks for a square and shows only the circle in it, so text fitted to the square loses its
// ends near the bottom, where the circle is narrower. Each part of the face gets a box whose corners lie
// in the circle instead (CircularFaceBoxTests), and the text shrinks to fit its box. The caption's sits
// just under the middle, where the circle is widest, so the words stay about as large as the square let
// them be, and the symbol gives up the room. Rejected: more padding, or a caption left at the foot, which
// shrink the words; and "Low" over "risk", which leaves less room for the symbol and lays the levels out
// in two ways, as "Moderate" is one word.
/// A box on the circular face, centered from side to side, as shares of the face's diameter.
struct CircularFaceBox: Equatable {
    /// How far the box's top is below the face's.
    let top: Double
    /// How wide the box is.
    let width: Double
    /// How tall the box is.
    let height: Double
}

extension CircularFaceBox {
    /// Where the symbol goes: over the middle.
    static let symbol = CircularFaceBox(top: 0.09, width: 0.42, height: 0.39)
    /// Where the words under the symbol go: "High risk", "Moderate", "Pressure".
    static let words = CircularFaceBox(top: 0.48, width: 0.86, height: 0.274)
    /// Where the age under the clock goes: only a few characters, so its box is narrower and taller, and
    /// it is drawn larger than the words.
    static let age = CircularFaceBox(top: 0.48, width: 0.66, height: 0.37)
    /// Where words without a symbol go: "No trend yet", or the "--" before any report.
    static let alone = CircularFaceBox(top: 0.25, width: 0.86, height: 0.5)
}
