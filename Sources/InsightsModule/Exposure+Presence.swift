import CalendarService
import TrainingSetModule

extension Exposure {
    /// Whether the event came before the hour `features` are of, or `nil` when they don't say.
    func isPresent(in features: TrainingExample.Features) -> Bool? {
        // One reading for each source, so no one switch grows past what a reader takes in at once.
        switch source {
        case .weather: weatherPresence(in: features)
        case .barometer: barometerPresence(in: features)
        case .airQuality: airPresence(in: features)
        case .location: travelPresence(in: features)
        case .calendar: schedulePresence(in: features)
        case .holidays: features.time?.isHoliday
        case .health: healthPresence(in: features)
        }
    }

    // Each switch below meets only the events of its own source, so its default never runs.
    private func weatherPresence(in features: TrainingExample.Features) -> Bool? {
        switch self {
        case .weatherPressureFellOverDay:
            features.weather.twentyFourHourChange.map { $0 <= -limit }
        case .weatherPressureRoseOverDay:
            features.weather.twentyFourHourChange.map { $0 >= limit }
        case .weatherPressureFellFast:
            features.weather.threeHourChange.map { $0 <= -limit }
        case .temperatureRoseOverDay:
            features.conditions.temperature?.twentyFourHourChange.map { $0 >= limit }
        case .temperatureFellOverDay:
            features.conditions.temperature?.twentyFourHourChange.map { $0 <= -limit }
        case .humidityRoseOverDay:
            features.conditions.relativeHumidity?.twentyFourHourChange.map { $0 >= limit }
        case .gustsPickedUp:
            features.conditions.windGusts?.twelveHourChange.map { $0 >= limit }
        case .wetDay:
            features.conditions.precipitation?.twentyFourHourTotal.map { $0 >= limit }
        default:
            nil
        }
    }

    private func barometerPresence(in features: TrainingExample.Features) -> Bool? {
        switch self {
        case .barometerPressureFellFast:
            features.barometer?.threeHourChange.map { $0 <= -limit }
        case .barometerPressureRoseFast:
            features.barometer?.threeHourChange.map { $0 >= limit }
        default:
            nil
        }
    }

    private func airPresence(in features: TrainingExample.Features) -> Bool? {
        switch self {
        case .unhealthyAir:
            features.airQuality.usAirQualityIndex.map { $0.level >= limit }
        case .fineParticles:
            features.airQuality.pm25.map { $0.level >= limit }
        case .ozone:
            features.airQuality.ozone.map { $0.level >= limit }
        case .pollen:
            features.airQuality.pollenLevels.max().map { $0 >= limit }
        default:
            nil
        }
    }

    private func travelPresence(in features: TrainingExample.Features) -> Bool? {
        switch self {
        case .timeZoneShift:
            features.travel.timeZoneShiftOverThreeDays.map { abs($0) >= limit }
        case .elevationChange:
            features.travel.elevationChangeOverDay.map { abs($0) >= limit }
        default:
            nil
        }
    }

    private func schedulePresence(in features: TrainingExample.Features) -> Bool? {
        switch self {
        case .busyDay:
            features.schedule.today.map { $0.bookedHours >= limit }
        case .dayBeforeBusyDay:
            features.schedule.tomorrow.map { $0.bookedHours >= limit }
        default:
            nil
        }
    }

    // A drink or a cup of coffee is in Health only when the person logs it, so a day without a log
    // reads as none once they log at all (a usual value of their own), and has no answer otherwise.
    // Whether an hour has an answer never turns on whether the event holds then, or the matched
    // sets and the ordinary days would keep the hours with the event that the others lose: each
    // answer rests on what the hour reads whatever its value (a night's sleep, a measurement, a
    // day's steps) or on what came before its day (a usual value, the cycle's tracking). So a drink
    // logged without a usual has no answer either, though it says the day held one.
    private func healthPresence(in features: TrainingExample.Features) -> Bool? {
        let health = features.health
        let usual = health.baselines
        return switch self {
        case .shortSleep:
            health.sleepHours.map { $0 < limit }
        case .lowHeartRateVariability:
            health.heartRateVariability.flatMap { level in usual.heartRateVariability.map { level.level <= $0 * share } }
        case .highRestingHeartRate:
            health.restingHeartRate.flatMap { level in usual.restingHeartRate.map { level.level >= $0 + limit } }
        case .raisedWristTemperature:
            health.wristTemperature.flatMap { level in usual.wristTemperature.map { level.level >= $0 + limit } }
        case .alcoholicDrinks:
            usual.alcoholicBeverages.map { _ in (health.alcoholicBeverages ?? 0) >= limit }
        case .extraCaffeine:
            usual.caffeine.map { (health.caffeine ?? 0) >= $0 + limit }
        case .fewerSteps:
            health.steps.flatMap { steps in usual.steps.map { steps <= $0 * share } }
        case .menstrualFlow:
            health.menstrualFlowToday
        default:
            healthDetailPresence(in: features)
        }
    }

    /// The share of the usual value a fall of ``threshold`` percent leaves.
    var share: Double {
        1 - limit / 100
    }

    // Every case that reads this has a threshold: the holiday, the flow, the high heart rate
    // notification, the ovulation test and the prodrome don't.
    var limit: Double {
        threshold ?? 0
    }
}

extension TrainingExample.AirQualityFeatures {
    fileprivate var pollenLevels: [Double] {
        [alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen].compactMap { $0?.level }
    }
}
