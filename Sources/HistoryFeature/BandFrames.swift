import SwiftUI

/// Where the bands of all the weather stand, in their own space (``BandFramesKey/space``), which what
/// is drawn behind them is laid out by.
struct BandFrames: Equatable {
    /// The frame that holds every band's plot, or nil before Swift Charts has laid one out.
    var plots: CGRect?
    /// The frame of each band's words, which the marks' lines leave clear.
    var words: [CGRect] = []

    /// These frames and `other`'s together.
    func union(_ other: BandFrames) -> BandFrames {
        let plots = plots.flatMap { mine in other.plots.map(mine.union) } ?? plots ?? other.plots
        return BandFrames(plots: plots, words: words + other.words)
    }
}

/// Carries the bands' frames up to what is drawn behind them.
struct BandFramesKey: PreferenceKey {
    static let defaultValue = BandFrames()

    /// The name of the coordinate space the frames are in.
    static let space = "weatherBands"

    static func reduce(value: inout BandFrames, nextValue: () -> BandFrames) {
        value = value.union(nextValue())
    }
}

extension View {
    /// Tells what is drawn behind the bands that these words stand here, so no line crosses them.
    func bandWords() -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: BandFramesKey.self, value: BandFrames(words: [geometry.frame(in: .named(BandFramesKey.space))]))
            }
        }
    }
}
