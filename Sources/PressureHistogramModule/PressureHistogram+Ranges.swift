import Foundation

// Beside the narrow buckets rather than in the history screen, so its tests run on the Mac; the
// screen still picks how many bars a phone's width reads well, and the buckets stay exact for
// VoiceOver's "most often".
/// A range of pressures one bar of a histogram stands for, and the hours or minutes the pressure
/// stood in it.
public struct PressureRange: Hashable, Sendable {
    /// The lowest pressure in the range.
    public let lowerBound: Measurement<UnitPressure>
    /// The pressure the range runs up to, not including it.
    public let upperBound: Measurement<UnitPressure>
    /// The hours (weather) or minutes (barometer) the pressure stood in the range.
    public let count: Int
}

extension PressureHistogram {
    /// How many of the histogram's buckets a range may join: each a 1, 2 or 5 times a power of ten,
    /// so a range's bounds land on round numbers of the buckets' width.
    public static let rangeWidths = [1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000]

    /// The buckets joined into at most `limit` ranges of one width, the narrowest width that does it
    /// from ``rangeWidths``, each range starting at a whole multiple of its width; lowest first,
    /// every range between the lowest and the highest included, with a count of zero where no
    /// reading fell. None when there are no buckets.
    ///
    /// - Parameter limit: The most ranges to give, at least 1.
    /// - Complexity: O(*b*) for the *b* buckets.
    public func ranges(atMost limit: Int) -> [PressureRange] {
        guard let first = buckets.first else { return [] }
        let width = first.upperBound.value - first.lowerBound.value
        // The buckets are contiguous and of one width, so the first one's index places them all.
        let firstIndex = Int((first.lowerBound.value / width).rounded())
        let lastIndex = firstIndex + buckets.count - 1
        // The widest, 2000 buckets, holds every pressure a histogram counts (below 2000 hPa) in one or
        // two ranges, so the fallback is for a limit of 1 alone.
        let joined = Self.rangeWidths.first { lastIndex / $0 - firstIndex / $0 + 1 <= max(limit, 1) } ?? 2_000
        let counts = Dictionary(buckets.enumerated().map { ((firstIndex + $0.offset) / joined, $0.element.count) }, uniquingKeysWith: +)
        let unit = first.lowerBound.unit
        return (firstIndex / joined ... lastIndex / joined).map { range in
            PressureRange(
                lowerBound: Measurement(value: Double(range * joined) * width, unit: unit),
                upperBound: Measurement(value: Double((range + 1) * joined) * width, unit: unit),
                count: counts[range, default: 0]
            )
        }
    }
}
