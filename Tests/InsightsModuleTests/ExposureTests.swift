import CalendarService
import Testing
import TrainingSetModule
@testable import InsightsModule

// Each event at its threshold, a little short of it, and at an hour without the value it reads. An
// event on a change in one direction (a fall, a rise) is written as the change a person would
// picture, so a fall of 6 is a change of -6; a travel event counts either way.
@Suite("InsightsModule: Exposure")
struct ExposureTests {
    // The hour's features with `value` where `exposure` reads it, or none of that value when nil.
    // Everything else stays missing, so nothing else can make the event present.
    @Test(arguments: Exposure.allCases.filter { $0.source == .weather })
    func aWeatherEventIsPresentFromItsThresholdAndAbsentShortOfIt(exposure: Exposure) throws {
        let threshold = try #require(exposure.threshold)
        func features(_ value: Double?) -> TrainingExample.Features {
            func series(threeHour: Double?, twentyFourHour: Double?) -> TrainingExample.SeriesFeatures {
                TrainingExample.SeriesFeatures(
                    level: 1_013,
                    rateOfChange: nil,
                    threeHourChange: threeHour,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: twentyFourHour
                )
            }
            func condition(twelveHour: Double? = nil, twentyFourHour: Double? = nil) -> TrainingExample.ConditionFeatures {
                TrainingExample.ConditionFeatures(
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: twelveHour,
                    twentyFourHourChange: twentyFourHour
                )
            }
            let none = series(threeHour: nil, twentyFourHour: nil)
            typealias Conditions = TrainingExample.WeatherConditionsFeatures
            switch exposure {
            case .weatherPressureFellOverDay, .weatherPressureRoseOverDay:
                return TrainingExample.Features(weather: series(threeHour: nil, twentyFourHour: value), barometer: nil)
            case .weatherPressureFellFast:
                return TrainingExample.Features(weather: series(threeHour: value, twentyFourHour: nil), barometer: nil)
            case .temperatureRoseOverDay, .temperatureFellOverDay:
                return TrainingExample.Features(
                    weather: none,
                    barometer: nil,
                    conditions: Conditions(temperature: value.map { condition(twentyFourHour: $0) })
                )
            case .humidityRoseOverDay:
                return TrainingExample.Features(
                    weather: none,
                    barometer: nil,
                    conditions: Conditions(relativeHumidity: value.map { condition(twentyFourHour: $0) })
                )
            case .gustsPickedUp:
                return TrainingExample.Features(
                    weather: none,
                    barometer: nil,
                    conditions: Conditions(windGusts: value.map { condition(twelveHour: $0) })
                )
            default:
                let precipitation = value.map {
                    TrainingExample.PrecipitationFeatures(
                        lastHour: 0,
                        threeHourTotal: nil,
                        sixHourTotal: nil,
                        twelveHourTotal: nil,
                        twentyFourHourTotal: $0
                    )
                }
                return TrainingExample.Features(weather: none, barometer: nil, conditions: Conditions(precipitation: precipitation))
            }
        }
        let falls: Set<Exposure> = [.weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast, .temperatureFellOverDay]
        let either: Set<Exposure> = [.timeZoneShift, .elevationChange]
        let direction: Double = falls.contains(exposure) ? -1 : 1
        let short = threshold - 0.01
        var expected: [Bool?] = [true, false, false, nil]
        var values: [Double?] = [direction * threshold, direction * short, -direction * threshold, nil]
        if either.contains(exposure) {
            expected = [true, false, true, false, nil]
            values = [threshold, short, -threshold, -short, nil]
        }

        let actual = values.map { exposure.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test(arguments: Exposure.allCases.filter { $0.source == .barometer || $0.source == .airQuality })
    func aBarometerOrAirEventIsPresentFromItsThresholdAndAbsentShortOfIt(exposure: Exposure) throws {
        let threshold = try #require(exposure.threshold)
        func features(_ value: Double?) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            func air(_ level: Double?) -> TrainingExample.AirQualityValueFeatures? {
                level.map { TrainingExample.AirQualityValueFeatures(level: $0, twentyFourHourChange: nil) }
            }
            typealias Air = TrainingExample.AirQualityFeatures
            switch exposure {
            case .barometerPressureFellFast, .barometerPressureRoseFast:
                let barometer = value.map {
                    TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: $0, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    )
                }
                return TrainingExample.Features(weather: weather, barometer: barometer)
            case .unhealthyAir:
                return TrainingExample.Features(weather: weather, barometer: nil, airQuality: Air(usAirQualityIndex: air(value)))
            case .fineParticles:
                return TrainingExample.Features(weather: weather, barometer: nil, airQuality: Air(pm25: air(value)))
            case .ozone:
                return TrainingExample.Features(weather: weather, barometer: nil, airQuality: Air(ozone: air(value)))
            default:
                // The highest of the six pollens counts; here the last, over a lower first.
                return TrainingExample.Features(
                    weather: weather,
                    barometer: nil,
                    airQuality: Air(alderPollen: air(value.map { _ in 1 }), ragweedPollen: air(value))
                )
            }
        }
        let falls: Set<Exposure> = [.weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast, .temperatureFellOverDay]
        let either: Set<Exposure> = [.timeZoneShift, .elevationChange]
        let direction: Double = falls.contains(exposure) ? -1 : 1
        let short = threshold - 0.01
        var expected: [Bool?] = [true, false, false, nil]
        var values: [Double?] = [direction * threshold, direction * short, -direction * threshold, nil]
        if either.contains(exposure) {
            expected = [true, false, true, false, nil]
            values = [threshold, short, -threshold, -short, nil]
        }

        let actual = values.map { exposure.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test(arguments: Exposure.allCases.filter { $0.source == .location || $0.source == .calendar })
    func aTravelOrCalendarEventIsPresentFromItsThresholdAndAbsentShortOfIt(exposure: Exposure) throws {
        let threshold = try #require(exposure.threshold)
        func features(_ value: Double?) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            func day(_ hours: Double?) -> CalendarDayLoad? {
                hours.map { CalendarDayLoad(bookedHours: $0, timedEvents: 1, allDayEvents: 0) }
            }
            switch exposure {
            case .timeZoneShift:
                return TrainingExample.Features(
                    weather: weather,
                    barometer: nil,
                    travel: TrainingExample.TravelFeatures(timeZoneShiftOverThreeDays: value)
                )
            case .elevationChange:
                return TrainingExample.Features(
                    weather: weather,
                    barometer: nil,
                    travel: TrainingExample.TravelFeatures(elevationChangeOverDay: value)
                )
            case .busyDay:
                return TrainingExample.Features(weather: weather, barometer: nil, schedule: TrainingExample.ScheduleFeatures(today: day(value)))
            default:
                return TrainingExample.Features(weather: weather, barometer: nil, schedule: TrainingExample.ScheduleFeatures(tomorrow: day(value)))
            }
        }
        let falls: Set<Exposure> = [.weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast, .temperatureFellOverDay]
        let either: Set<Exposure> = [.timeZoneShift, .elevationChange]
        let direction: Double = falls.contains(exposure) ? -1 : 1
        let short = threshold - 0.01
        var expected: [Bool?] = [true, false, false, nil]
        var values: [Double?] = [direction * threshold, direction * short, -direction * threshold, nil]
        if either.contains(exposure) {
            expected = [true, false, true, false, nil]
            values = [threshold, short, -threshold, -short, nil]
        }

        let actual = values.map { exposure.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test func aHolidayIsPresentOnAHolidayAndMissingWhereHolidaysAreUnknown() {
        let weather = TrainingExample.SeriesFeatures(
            level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
        )
        func time(_ isHoliday: Bool?) -> TrainingExample.TimeFeatures {
            TrainingExample.TimeFeatures(hourSine: 0, hourCosine: 1, weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: isHoliday)
        }
        let expected: [Bool?] = [true, false, nil, nil]

        let actual = [
            TrainingExample.Features(weather: weather, barometer: nil, time: time(true)),
            TrainingExample.Features(weather: weather, barometer: nil, time: time(false)),
            TrainingExample.Features(weather: weather, barometer: nil, time: time(nil)),
            TrainingExample.Features(weather: weather, barometer: nil)
        ].map { Exposure.publicHoliday.isPresent(in: $0) }

        #expect(actual == expected)
    }

    @Test func eachEventHasItsThreshold() {
        let expected: [Double?] = [
            6, 6, 3, 3, 3, 5, 5, 20, 20, 10, 101, 35.5, 140, 50, 2, 500, 6, 6, nil, 6, 20, 5, 0.5, 3, 200, 50, nil,
            1.5, 1.5, 30, 5, 1_000, 50, 6, 50, 10, 70, nil, 80, 6, nil, nil
        ]

        let actual = Exposure.allCases.map(\.threshold)

        #expect(actual == expected)
    }

    @Test func eachEventSaysWhereItsDataCameFrom() {
        let expected: [Exposure.Source] = [
            .weather, .weather, .weather, .barometer, .barometer, .weather, .weather, .weather, .weather, .weather,
            .airQuality, .airQuality, .airQuality, .airQuality, .location, .location, .calendar, .calendar, .holidays,
            .health, .health, .health, .health, .health, .health, .health, .health,
            .health, .health, .health, .health, .health, .health, .health, .health, .health, .health, .health, .health, .health, .health, .health
        ]

        let actual = Exposure.allCases.map(\.source)

        #expect(actual == expected)
    }
}
