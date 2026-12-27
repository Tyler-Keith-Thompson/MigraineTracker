import BarometerService
import CalendarService
import Foundation
import HealthService
import PressureHistory
import WatchMovement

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
/// five minutes for the barometer, which records at most once a minute while the app is open. A
/// reading another supersedes (``/BarometerService/PressureReading/supersedes(_:)``), such as the
/// weather source's estimate of an hour still in progress once the hour's settled reading is there,
/// counts for nothing, its conditions, air and location included. Of the other readings taken at the
/// same moment, the lowest pressure counts. No reading after the hour counts,
/// so an example holds only what was known at its hour, as a prediction made then would. An hour
/// the history summed up (``/PressureHistory/HourlyPressure``) counts as one reading of its mean
/// taken at the end of its hour, the moment all of it was known, so it gives the pressure at the
/// whole hour after its start; one that stands for no reading doesn't count.
///
/// **The features** (``TrainingExample/Features``) are each series' pressure at the hour and its
/// change over the last 1, 3, 6, 12 and 24 hours. A change is missing when the series has no
/// pressure at the earlier hour; the barometer's features are all missing when it has none at the
/// hour itself. Nothing missing is filled in. The barometer's series is the history's, merged from
/// the iPhone's readings and an iPad's: its pressure at an hour is an iPhone's reading in the five
/// minutes when there is one, else an iPad's, and a change between an iPhone's pressure and an
/// iPad's is missing, as the two devices sit at their own heights. So is a change between two
/// places more than 2 km apart (``/BarometerService/Coordinate/isSamePlace(as:)``), each reading
/// at its own location or its device's nearest within the hour, as a barometer reads the climb
/// between them; two readings either of whose places is unknown are compared, as an unlocated
/// reading can't show a move. The weather's changes
/// are never cut this way: its sea-level pressure is corrected for height.
///
/// **What follows** each hour (``TrainingExample/ForecastFeatures``): the weather's pressure, its
/// temperature and its relative humidity 6, 12 and 24 hours after the hour less their value at it,
/// and the lowest pressure of the 24 hours after, less the hour's, with how many hours after it
/// comes. They are read from the history where it holds the later hour, and from the forecast's
/// readings given where it doesn't, so the example of the hour of now carries what the forecast
/// says of the day ahead, and an example of a past hour what the weather did. A change is missing
/// when neither gives the later hour, and the low when either misses one of the 24 hours. They are
/// weather alone, which a forecast knows as well, so they say nothing of the label.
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
/// Beside the weather comes the context the person lives it in, none of it asked of a server:
///
/// - **The time** (``TrainingExample/TimeFeatures``): the hour's time of day and day of the week in
///   the calendar given, each as a point on a circle, whether the day is a weekend day there, and
///   whether it is a public holiday of the ``PublicHolidays`` given, missing without them.
/// - **The daylight** (``TrainingExample/DaylightFeatures``) where the person was at the hour: the
///   day's length, its sunrise and sunset by the calendar's clock, and whether the sun is up, worked
///   out with the NOAA solar calculator; missing when no reading gives a location for the hour.
/// - **The travel** (``TrainingExample/TravelFeatures``): how far the local solar time moved over
///   the last 24 and 72 hours, and the ground's height over the last 24, from the locations the
///   readings carry and the heights the weather source gives, each 0 below a trip's (2 hours, 500
///   meters), and missing when the locations or heights aren't known.
/// - **The calendar** (``TrainingExample/ScheduleFeatures``): the hours booked and the events of
///   the hour's day and the next, from the ``/CalendarService/CalendarLoad`` given, missing without
///   one.
/// - **Health** (``TrainingExample/HealthFeatures``), from the ``/HealthService/HealthSamples``
///   given, each missing without them: the hours asleep in the main sleep (the longest session of
///   sleep, records less than 2 hours apart, that was over within the 18 hours up to the hour), the
///   heart rate variability, the resting heart rate, the respiratory rate, the blood oxygen and the
///   wrist temperature (each its latest value and its change from the day before), the steps, the
///   exercise, the noise, the daylight, the caffeine, the alcohol and the water, each over the 24
///   hours up to the hour, whether a flow record started that day (once a record in the 60 days
///   before says the person keeps track) and the days since the period started, the latest mood, how
///   often the person noted nausea, dizziness, fatigue, a change in appetite or in mood, and the
///   doses taken of the medications they share: those from a reminder over the 24 hours up to the
///   hour and the hours since the last, and those taken as needed over the 30 days that end
///   ``horizonInHours`` before the hour and the hours since the last of them, as a dose taken as
///   needed so often marks an attack already starting. The counts are 0 when the doses were read and
///   none fell in their span, and missing when they weren't read. A measurement counts once it ended
///   and a record of a day, a moment or a dose once it started, so no sample after the hour counts. A
///   value that isn't a finite number, or a sample that ends before it starts, is damaged and doesn't
///   count. Beside them come the person's usual values (``TrainingExample/HealthBaselines``): the
///   median over 30 rolling 24-hour spans before the 24 hours up to the hour of the heart rate
///   variability, the resting heart rate, the wrist temperature, the steps, the caffeine, the
///   drinks, the breathing disturbances during sleep, the blood pressure and each dietary amount,
///   which nothing in those 24 hours moves. The water and the hours since food are read only for a
///   person who keeps that log, one logged on at least 5 of the 7 days before the hour's day, the
///   water then 0 for a day without any and the hours capped at 48. Then the detail: the main
///   sleep's time in bed and stages, and from noon on the person's clock the night of the hour's day
///   (the main sleep read at noon) against the usual bedtime, wake time and deep sleep of the 30
///   days before, each read at its own noon (``TrainingExample/HealthSleepFeatures``), the other
///   symptoms in six groups (``TrainingExample/HealthSymptomFeatures``), the cycle beside the flow
///   (``TrainingExample/HealthCycleFeatures``), the diet against the usual and the hours since food
///   (``TrainingExample/HealthDietFeatures``), the vitals and activity
///   (``TrainingExample/HealthVitalFeatures``), the mindfulness, the State of Mind in groups and the
///   headphones' sound (``TrainingExample/HealthMindFeatures``), and the day's highest UV index.
/// - **The movement** (``TrainingExample/MovementFeatures``), from the
///   ``/WatchMovement/ReceivedMovementHour`` values given: the watch's mean movement over the 24
///   hours before the hour and the share of them it lay still, each missing under 3 hours, and each
///   one's change from the day before over the clock hours held on both days, missing under 3 of
///   them. An hour of movement counts only when the watch looks worn, and only once it had both ended
///   and arrived on the iPhone by the example's hour: it arrives when the person next opens the watch
///   app, often to log a migraine, so one counted sooner would tell of what came after.
/// - **The log** (``TrainingExample/LogFeatures``), from the ``PainLog`` given: for the attacks of the
///   model's own kind and the entries of each other kind, how many started in the 24 hours and the 7
///   days up to the hour and how long ago the latest did, and how often the entries of the last 3 days
///   noted each trigger. An entry counts only at the hours from when it was logged or last
///   changed, so one added or changed later says nothing of the hours before. All missing without a log and
///   before the person began logging.
///
/// A location's latitude outside -90 through 90 or longitude outside -180 through 180, or a height
/// outside -500 through 9,000 meters, is damaged and doesn't count.
///
/// **The label** is `true` when a logged migraine started after the hour and no later than
/// ``horizonInHours`` after it. Every hour keeps its example, those during or just after a migraine
/// included. The examples of the last ``horizonInHours`` before the migraine log was last read can
/// still turn `true`, so the range should end that long before it.
///
/// **The weight** (``TrainingExample/weight``) is 1, or with a ``PainLog`` what it gives the hour
/// (``PainLog/weight(at:label:horizonInHours:)``): more for an hour the person's No speaks for, less
/// for one far from anything they logged or answered.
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
    /// Each hour the forecast given has a pressure for and the history doesn't hold, whether in the
    /// range or not, earliest first; none without a forecast.
    public let forecastHours: [ForecastHour]

    /// The examples `entries` and `migraineStarts` give for the whole hours in `hours`.
    ///
    /// - Parameters:
    ///   - entries: The history's entries from both sources, in any order, from at least a day before
    ///     `hours` so the first examples have their 24-hour changes and totals, and to a day after
    ///     them so the last have the hours that follow.
    ///   - migraineStarts: When each logged migraine started, in any order.
    ///   - hours: The hours to make examples for: every whole hour from its lower bound up to, not
    ///     including, its upper bound.
    ///   - horizonInHours: How many hours after an example's hour a migraine may start and label it
    ///     `true`; ``defaultHorizonInHours`` unless given.
    ///   - calendar: The calendar and time zone the time features, the daylight's clock times and the
    ///     calendar's days are counted in, and whose region says which days are a weekend;
    ///     ``gregorianInGMT`` unless given.
    ///   - holidays: The public holidays where the person is, or `nil` when the app doesn't know
    ///     them; `nil` unless given.
    ///   - calendarLoad: How busy each day of the person's calendar is, counted in `calendar`, or
    ///     `nil` when they haven't let the app read it; `nil` unless given.
    ///   - health: The Health data the person lets the app read, from ``healthLookBack`` before
    ///     `hours` so the first examples have their periods; none unless given.
    ///   - forecast: The weather source's forecast for the hours the history doesn't hold yet, its
    ///     readings those whose source is ``/BarometerService/PressureSource/forecast`` (any other
    ///     is passed over), in any order; it gives no example of its own, only the hours after the
    ///     examples that the history doesn't hold and the ``forecastHours``. None unless given.
    ///   - movement: How much the person's watch moved in each hour, and when each arrived, in any
    ///     order, from ``movementLookBack`` before `hours` so the first examples have their changes; none unless
    ///     given.
    ///   - log: What the person logged, as a model of one kind reads it, or `nil` for examples
    ///     without the log's features, each counting 1; `nil` unless given.
    /// - Throws: ``NonPositiveHorizon`` when `horizonInHours` is below 1.
    /// - Complexity: O(*n* + *e* log *e* + *m* log *m* + *s* log *s*) for *n* entries, the *e* hours
    ///   with a weather reading, *m* migraine starts and *s* Health samples, and O(*v*) for *v* hours of
    ///   movement; each example reads the
    ///   72 hours before it for the travel and the 48 before it for the movement, and each kind's samples in O(log *s*), the sleep's
    ///   sessions around it in O(*k* log *k*) for those *k*, and the whole log.
    public init(
        entries: some Sequence<PressureHistoryEntry>,
        migraineStarts: some Sequence<Date>,
        hours: Range<Date>,
        horizonInHours: Int = TrainingSet.defaultHorizonInHours,
        calendar: Calendar = TrainingSet.gregorianInGMT,
        holidays: PublicHolidays? = nil,
        calendarLoad: CalendarLoad? = nil,
        health: HealthSamples = HealthSamples(),
        forecast: [PressureReading] = [],
        movement: [ReceivedMovementHour] = [],
        log: PainLog? = nil
    ) throws(NonPositiveHorizon) {
        guard horizonInHours > 0 else {
            throw NonPositiveHorizon()
        }
        let entries = entries.removingSuperseded()
        // Each barometer reading's place, its own location or its device's nearest within the hour
        // (LocationFixes), so a change is worked out only within one place.
        let samples = zip(entries, entries.map(\.reading).places()).compactMap { entry, place in entry.sample(at: place) }
        let weather = HourlyLevels(samples: samples.filter { $0.source == .weather }.map(\.timedValue), tolerance: Self.weatherTolerance)
        let barometer = HourlyLevels(samples: samples.filter { $0.source == .barometer }.map(\.timedValue), tolerance: Self.barometerTolerance)
        let conditions = ConditionLevels(readings: entries.compactMap(\.conditionsReading), tolerance: Self.weatherTolerance)
        let airQuality = AirQualityLevels(readings: entries.compactMap(\.airQualityReading), tolerance: Self.weatherTolerance)
        let ahead = WeatherAhead(weather: weather, conditions: conditions, forecast: forecast, tolerance: Self.weatherTolerance)
        let track = LocationTrack(entries: entries, tolerance: Self.weatherTolerance)
        let healthLevels = HealthLevels(health)
        let movementLevels = MovementLevels(movement)
        let starts = migraineStarts.map(\.timeIntervalSince1970).filter(Sample.dates.contains).sorted()
        let horizon = Double(horizonInHours) * HourlyLevels.secondsPerHour
        var nextStart = starts.startIndex
        self.horizonInHours = horizonInHours
        forecastHours = ahead.forecastOnlyHours.compactMap { ForecastHour(ahead, at: $0) }
        examples = weather.hours
            .filter { hours.contains(Date(timeIntervalSince1970: HourlyLevels.time(ofHour: $0))) }
            .sorted()
            .compactMap { hour in
                let time = HourlyLevels.time(ofHour: hour)
                // The hours rise, so the first start after one is never before the last one's.
                while nextStart < starts.endIndex, starts[nextStart] <= time {
                    nextStart += 1
                }
                guard let weatherFeatures = TrainingExample.SeriesFeatures(levels: weather, at: hour) else { return nil }
                let date = Date(timeIntervalSince1970: time)
                let label = nextStart < starts.endIndex && starts[nextStart] <= time + horizon
                return TrainingExample(
                    hour: date,
                    features: TrainingExample.Features(
                        weather: weatherFeatures,
                        barometer: TrainingExample.SeriesFeatures(levels: barometer, at: hour),
                        conditions: TrainingExample.WeatherConditionsFeatures(levels: conditions, at: hour),
                        forecast: TrainingExample.ForecastFeatures(ahead, after: hour),
                        airQuality: TrainingExample.AirQualityFeatures(levels: airQuality, at: hour),
                        time: TrainingExample.TimeFeatures(date, in: calendar, holidays: holidays),
                        daylight: track[hour].map { TrainingExample.DaylightFeatures(at: date, location: $0, in: calendar) },
                        travel: TrainingExample.TravelFeatures(track: track, at: hour),
                        schedule: TrainingExample.ScheduleFeatures(date, in: calendar, load: calendarLoad),
                        health: TrainingExample.HealthFeatures(levels: healthLevels, at: hour, horizon: horizon, in: calendar),
                        movement: TrainingExample.MovementFeatures(levels: movementLevels, at: hour),
                        log: log.map { TrainingExample.LogFeatures($0, at: date) } ?? TrainingExample.LogFeatures()
                    ),
                    label: label,
                    weight: log?.weight(at: date, label: label, horizonInHours: horizonInHours) ?? 1
                )
            }
    }

    /// The Gregorian calendar in GMT, in the United States' region: the calendar a training set
    /// counts its days in unless given another.
    public static var gregorianInGMT: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    // The days since a period started reach 60 back, and the flow before it two more decide whether
    // it started then, as an ovulation test in the 60 days before the last 2 decides whether the
    // person tests; the body mass's change reads 60 days back, and the baselines' 31 days, the usual
    // bedtime's 30 nights included, fit inside them.
    /// How long before the first hour the Health samples should start, so each example has all it
    /// reads, its baselines included: 62 days.
    public static let healthLookBack: TimeInterval = 62 * 24 * 60 * 60

    /// How long before the first hour the hours of movement should start, so each example has all it
    /// reads: 48 hours, the day before it and the day that one is compared with.
    public static let movementLookBack: TimeInterval = 48 * 60 * 60

    /// How long before an hour a weather reading may be taken and still give its pressure: half an
    /// hour.
    static let weatherTolerance: TimeInterval = 30 * 60
    /// How long before an hour a barometer reading may be taken and still give its pressure: five
    /// minutes.
    static let barometerTolerance: TimeInterval = 5 * 60
}
