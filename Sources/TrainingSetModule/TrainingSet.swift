import BarometerService
import Foundation
import PressureHistory

/// The examples the migraine model learns from: one for each whole hour that has a weather reading,
/// with the weather features of that hour, labelled with whether a migraine started in the hours
/// after it.
///
/// Hours are whole hours of UTC, counted from 1970, with no calendar or time zone. An hour that
/// falls in the range asked for gets an example when the weather source has a reading for it, and
/// is skipped when it has none.
///
/// **A series' pressure at an hour** is its latest reading taken at the hour or in the tolerance
/// before it, in hectopascals: half an hour for the weather source, which reports on the hour, and
/// five minutes for the barometer, which records at most once a minute while the app is open. Of
/// readings taken at the same moment, the lowest pressure counts. No reading after the hour counts,
/// so an example holds only what was known at its hour, as a prediction made then would. An hour
/// the history summed up (``/PressureHistory/HourlyPressure``) counts as one reading of its mean
/// taken at the end of its hour, the moment all of it was known, so it gives the pressure at the
/// whole hour after its start; one that stands for no reading doesn't count.
///
/// **The features** (``TrainingExample/Features``) are each series' pressure at the hour and its
/// change over the last 1, 3, 6, 12 and 24 hours. A change is missing when the series has no
/// pressure at the earlier hour; the barometer's features are all missing when it has none at the
/// hour itself. Nothing missing is filled in.
///
/// Beside the pressure come the weather source's other conditions
/// (``TrainingExample/WeatherConditionsFeatures``), each read from the weather readings that carry it
/// as the pressure is, in fixed units: the temperature, the dew point and the apparent temperature
/// in degrees Celsius, the relative humidity and the cloud cover in percent, the wind speed and the
/// gusts in kilometers an hour, each as its change over the last 3, 6, 12 and 24 hours, not its
/// value at the hour; and the precipitation in millimeters, the hour's and the totals of the last
/// 3, 6, 12 and 24 hours. A condition is missing at an hour no reading gives it for, as for readings
/// kept before the app asked for the conditions; a change or a total is missing when one of the
/// hours it needs is. A value no surface weather could have (a temperature past 100 °C either way,
/// a percentage outside 0 through 100, a wind past 500 km/h, precipitation below 0 or past 500 mm)
/// is damaged and doesn't count.
///
/// With them comes the air quality source's air (``TrainingExample/AirQualityFeatures``), each value
/// read from the weather readings that carry it as the pressure is: PM2.5, PM10, ozone and nitrogen
/// dioxide in micrograms per cubic meter, the US Air Quality Index, and the pollen of alder, birch,
/// grass, mugwort, olive and ragweed in grains per cubic meter, each as its level at the hour and its
/// change over the last 24 hours. A value is missing at an hour no reading gives it for, as for the
/// pollen outside Europe and for readings kept before the app asked about the air; the change is
/// missing when the value is 24 hours earlier. A value below 0, a pollutant past 5,000 µg/m³, an
/// index past 1,000 or a pollen count past 100,000 grains is damaged and doesn't count.
///
/// **The label** is `true` when a logged migraine started after the hour and no later than
/// ``horizonInHours`` after it. Every hour keeps its example, those during or just after a migraine
/// included. The examples of the last ``horizonInHours`` before the migraine log was last read can
/// still turn `true`, so the range should end that long before it.
///
/// A reading whose pressure isn't a finite number above 0 and below 2000 hPa, about twice the
/// sea-level average and more than anywhere a person can be, or whose date isn't between
/// `Date.distantPast` and `Date.distantFuture`, is damaged and doesn't count; neither does such a
/// migraine start.
///
/// The same entries and starts give the same examples, in any order: the examples run oldest
/// first.
///
/// ```swift
/// let trainingSet = try TrainingSet(
///     entries: history,
///     migraineStarts: migraines.map(\.start),
///     hours: ninetyDaysAgo ..< yesterday
/// )
/// // trainingSet.examples.first?.features.weather.threeHourChange == -2.4
/// ```
public struct TrainingSet: Hashable, Sendable {
    // A day ahead, the span the home screen's risk and its notification speak for (charter D5).
    /// The hours after an example's hour a migraine may start in and label it `true`, unless given:
    /// 24.
    public static let defaultHorizonInHours = 24

    /// The hours after an example's hour a migraine may start in and label it `true`.
    public let horizonInHours: Int
    /// One example for each whole hour in the range that has a weather reading, oldest first.
    public let examples: [TrainingExample]

    /// The examples `entries` and `migraineStarts` give for the whole hours in `hours`.
    ///
    /// - Parameters:
    ///   - entries: The history's entries from both sources, in any order, from at least a day before
    ///     `hours` so the first examples have their 24-hour changes and totals.
    ///   - migraineStarts: When each logged migraine started, in any order.
    ///   - hours: The hours to make examples for: every whole hour from its lower bound up to, not
    ///     including, its upper bound.
    ///   - horizonInHours: How many hours after an example's hour a migraine may start and label it
    ///     `true`; ``defaultHorizonInHours`` unless given.
    /// - Throws: ``NonPositiveHorizon`` when `horizonInHours` is below 1.
    /// - Complexity: O(*n* + *e* log *e* + *m* log *m*) for *n* entries, the *e* hours with a weather
    ///   reading, and *m* migraine starts.
    public init(
        entries: some Sequence<PressureHistoryEntry>,
        migraineStarts: some Sequence<Date>,
        hours: Range<Date>,
        horizonInHours: Int = TrainingSet.defaultHorizonInHours
    ) throws(NonPositiveHorizon) {
        guard horizonInHours > 0 else {
            throw NonPositiveHorizon()
        }
        let entries = Array(entries)
        let samples = entries.compactMap(\.sample)
        let weather = HourlyLevels(samples: samples.filter { $0.source == .weather }.map(\.timedValue), tolerance: Self.weatherTolerance)
        let barometer = HourlyLevels(samples: samples.filter { $0.source == .barometer }.map(\.timedValue), tolerance: Self.barometerTolerance)
        let conditions = ConditionLevels(readings: entries.compactMap(\.conditionsReading), tolerance: Self.weatherTolerance)
        let airQuality = AirQualityLevels(readings: entries.compactMap(\.airQualityReading), tolerance: Self.weatherTolerance)
        let starts = migraineStarts.map(\.timeIntervalSince1970).filter(Sample.dates.contains).sorted()
        let horizon = Double(horizonInHours) * HourlyLevels.secondsPerHour
        var nextStart = starts.startIndex
        self.horizonInHours = horizonInHours
        examples = weather.hours
            .filter { hours.contains(Date(timeIntervalSince1970: HourlyLevels.time(ofHour: $0))) }
            .sorted()
            .compactMap { hour in
                let time = HourlyLevels.time(ofHour: hour)
                // The hours rise, so the first start after one is never before the last one's.
                while nextStart < starts.endIndex, starts[nextStart] <= time {
                    nextStart += 1
                }
                guard let weatherFeatures = TrainingExample.SeriesFeatures(levels: weather, at: hour) else {
                    return nil
                }
                return TrainingExample(
                    hour: Date(timeIntervalSince1970: time),
                    features: TrainingExample.Features(
                        weather: weatherFeatures,
                        barometer: TrainingExample.SeriesFeatures(levels: barometer, at: hour),
                        conditions: TrainingExample.WeatherConditionsFeatures(levels: conditions, at: hour),
                        airQuality: TrainingExample.AirQualityFeatures(levels: airQuality, at: hour)
                    ),
                    label: nextStart < starts.endIndex && starts[nextStart] <= time + horizon
                )
            }
    }

    /// How long before an hour a weather reading may be taken and still give its pressure: half an
    /// hour.
    static let weatherTolerance: TimeInterval = 30 * 60
    /// How long before an hour a barometer reading may be taken and still give its pressure: five
    /// minutes.
    static let barometerTolerance: TimeInterval = 5 * 60
}
