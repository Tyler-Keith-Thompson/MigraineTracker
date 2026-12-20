import BarometerService
import Foundation
import PressureUnits

/// How often the air pressure stood in each range, from one source's readings: a histogram.
///
/// Only the readings of ``source`` count, at most one in each stretch of the source's sample
/// spacing: an hour for the weather source, which reports hourly, and a minute for the barometer,
/// which reads many times a minute while the app is open. In each stretch, aligned to whole hours or
/// minutes, the earliest reading counts; a reading another supersedes
/// (``/BarometerService/PressureReading/supersedes(_:)``) doesn't; between readings taken at the same
/// moment, the one with the lower pressure. So a bucket's ``Bucket/count`` is the hours (weather) or minutes (barometer)
/// the pressure spent in it.
///
/// Each kept reading's pressure is converted to ``unit`` and rounded as every screen writes it
/// (``/PressureUnits/PressureUnit/rounded(_:)``), then counted in the bucket that holds it. Buckets
/// are 1 hPa wide in hectopascals and 0.03 inHg wide in inches of mercury, each starting at a whole
/// multiple of its width and holding the pressures from its lower bound up to, not including, its
/// upper bound.
///
/// A reading whose pressure isn't a finite number above 0 and below 2000 hPa, about twice the
/// sea-level average and more than anywhere a person can be, is damaged and doesn't count.
///
/// ```swift
/// let histogram = PressureHistogram(readings: history, source: .weather, unit: .hectopascals)
/// // histogram.buckets.map(\.count) == [3, 0, 5]: 3 hours at 1012 hPa, none at 1013, 5 at 1014
/// ```
public struct PressureHistogram: Hashable, Sendable {
    /// The source whose readings were counted.
    public let source: PressureSource
    /// The unit the buckets' bounds are in.
    public let unit: PressureUnit
    /// The buckets from the one holding the lowest counted pressure to the one holding the highest,
    /// lowest first, every bucket between them included, with a count of zero where no reading fell;
    /// none when no reading counted.
    public let buckets: [Bucket]
    /// The lowest and the highest counted pressure, in ``unit`` and rounded as every screen writes
    /// them, or `nil` when no reading counted.
    public let pressureRange: ClosedRange<Measurement<UnitPressure>>?

    /// The histogram of the `source` readings among `readings`, in `unit`.
    ///
    /// - Parameters:
    ///   - readings: Readings from any source, in any order.
    ///   - source: The source whose readings count.
    ///   - unit: The unit to bin and write the pressures in.
    /// - Complexity: O(*n*) for *n* readings, and O(*b*) for the *b* buckets, at most 2000.
    public init(readings: some Sequence<PressureReading>, source: PressureSource, unit: PressureUnit) {
        // Superseded readings go first, as in every reader of the weather series: an hour whose
        // settled reading is damaged counts no reading, rather than the estimate it replaced.
        let steps = readings
            .removingSuperseded()
            .filter { $0.source == source && Self.countedPressures.contains($0.pressure) }
            .earliestInEachStretch(of: source.sampleSpacing)
            .compactMap { unit.steps(of: $0.pressure) }
        self.source = source
        self.unit = unit
        guard let lowest = steps.min(), let highest = steps.max() else {
            buckets = []
            pressureRange = nil
            return
        }
        let counts = Dictionary(steps.map { ($0 / unit.bucketSteps, 1) }, uniquingKeysWith: +)
        buckets = (lowest / unit.bucketSteps ... highest / unit.bucketSteps).map { index in
            Bucket(
                lowerBound: unit.measurement(ofSteps: index * unit.bucketSteps),
                upperBound: unit.measurement(ofSteps: (index + 1) * unit.bucketSteps),
                count: counts[index, default: 0]
            )
        }
        pressureRange = unit.measurement(ofSteps: lowest) ... unit.measurement(ofSteps: highest)
    }

    /// The bucket the pressure stood in most often, the lowest of those tied, or `nil` when there
    /// are no buckets.
    public var mostCommon: Bucket? {
        // max(by:) keeps the first of equal elements, and the buckets go lowest first.
        buckets.max { $0.count < $1.count }
    }

    /// The pressures a reading may have and count: above 0 and below 2000 hPa.
    static let countedPressures = Measurement(value: 0, unit: UnitPressure.hectopascals).nextUp
        ..< Measurement(value: 2_000, unit: UnitPressure.hectopascals)
}

extension Measurement<UnitPressure> {
    /// The smallest pressure above this one, in the same unit.
    fileprivate var nextUp: Self {
        Measurement(value: value.nextUp, unit: unit)
    }
}

extension PressureSource {
    /// How far apart the readings that count are, at most one in each stretch: an hour for the
    /// weather source and its forecast, a minute for the barometer.
    fileprivate var sampleSpacing: TimeInterval {
        switch self {
        case .weather, .forecast: TimeInterval(60 * 60)
        case .barometer: TimeInterval(60)
        }
    }
}

extension Sequence<PressureReading> {
    /// The earliest reading in each stretch of `spacing` seconds, aligned to the reference date, and
    /// of those taken at the same moment the one with the lower pressure; in no set order.
    fileprivate func earliestInEachStretch(of spacing: TimeInterval) -> some Collection<PressureReading> {
        reduce(into: [Double: PressureReading]()) { earliest, reading in
            let stretch = (reading.timestamp.timeIntervalSinceReferenceDate / spacing).rounded(.down)
            if let kept = earliest[stretch], (kept.timestamp, kept.pressure) <= (reading.timestamp, reading.pressure) {
                return
            }
            earliest[stretch] = reading
        }
        .values
    }
}

/// How a unit's pressures are binned: in the smallest step the unit is written in, and buckets a
/// whole number of those steps wide.
private struct Binning {
    /// How many of the unit's smallest written steps make one of the unit.
    let stepsPerUnit: Double
    /// How many of those steps a bucket is wide.
    let bucketSteps: Int
}

extension PressureUnit {
    /// How the unit's pressures are binned: hundredths of an inch of mercury, 3 to a bucket, or
    /// whole hectopascals, 1 to a bucket.
    private var binning: Binning {
        switch self {
        case .inchesOfMercury: Binning(stepsPerUnit: 100, bucketSteps: 3)
        case .hectopascals: Binning(stepsPerUnit: 1, bucketSteps: 1)
        }
    }

    /// How many of the unit's smallest written steps a bucket is wide.
    fileprivate var bucketSteps: Int {
        binning.bucketSteps
    }

    // In whole steps, so every bucket's bounds are exact and a pressure written on a bound falls in
    // the bucket that starts there; 29.91 / 0.03 in doubles is 996.9999999999999.
    /// `pressure` rounded as the unit writes it, counted in the unit's smallest written steps:
    /// 29.92 inHg is 2992, 1013 hPa is 1013.
    fileprivate func steps(of pressure: Measurement<UnitPressure>) -> Int? {
        Int(exactly: (rounded(pressure).value * binning.stepsPerUnit).rounded())
    }

    /// The pressure `steps` of the unit's smallest written steps make, in the unit.
    fileprivate func measurement(ofSteps steps: Int) -> Measurement<UnitPressure> {
        Measurement(value: Double(steps) / binning.stepsPerUnit, unit: dimension)
    }
}
