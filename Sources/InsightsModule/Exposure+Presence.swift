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

    // Every case but the holiday has a threshold, and the holiday never reads this.
    private var limit: Double {
        threshold ?? 0
    }
}

extension TrainingExample.AirQualityFeatures {
    fileprivate var pollenLevels: [Double] {
        [alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen].compactMap { $0?.level }
    }
}
