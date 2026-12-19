// Property tests: any examples give the model a naive reference fits, and every probability it gives
// is one. Each test is self-contained; see LogisticRegressionTests.swift for hand-worked cases.

import CalendarService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite("MigrainePrediction: properties", .timeLimit(.minutes(1)))
struct LogisticRegressionPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Up to 100 examples, each feature missing one time in four and the barometer one in three, the
    // labels true two times in five; some draws give no examples, one label or fewer than 24 hours
    // before a migraine, which both must refuse. A tenth of the queries reach past the training's
    // spread, where both hold the scaled numbers to 5. The weather's conditions come from a stream
    // of their own, the generator jumped 2^128 draws on, so the pressure's draws stay what they were
    // before the conditions: each condition missing one time in four, and each change or total one
    // time in four. The air comes from a stream jumped 2^128 draws past the conditions', each value
    // missing one time in four and its change one time in four. The context comes from a stream
    // jumped 2^128 draws past the air's: the time, the daylight and each day of the calendar each
    // missing one time in four, the holiday, sunrise and sunset, and each travel value one time in
    // four. Health comes from a stream jumped 2^128 draws past the context's: each of its numbers
    // missing one time in four, each level's change one time in four. Half the fits weigh the
    // pressure alone; the other half the conditions, the air, the context and Health too.
    // Forty seeds: each fits the model twice, and the reference the slow way.
    @Test("Any examples give the model a naive reference fits", .tags(.randomized))
    func anyExamplesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 40, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var conditionsGenerator = generator.jumped()
            var airGenerator = conditionsGenerator.jumped()
            var contextGenerator = airGenerator.jumped()
            var healthGenerator = contextGenerator.jumped()
            func healthNumber(_ range: ClosedRange<Int>) -> Double? {
                healthGenerator.bernoulli(0.25) ? nil : Double(healthGenerator.integer(in: range)) / 10
            }
            func healthCount() -> Int? {
                healthGenerator.bernoulli(0.25) ? nil : healthGenerator.integer(in: 1 ... 5)
            }
            func healthLevel(_ range: ClosedRange<Int>) -> TrainingExample.HealthLevelFeatures? {
                guard let level = healthNumber(range) else { return nil }
                return TrainingExample.HealthLevelFeatures(level: level, twentyFourHourChange: healthNumber(-100 ... 100))
            }
            // The draws in this order, as arguments are evaluated left to right.
            func health() -> TrainingExample.HealthFeatures {
                TrainingExample.HealthFeatures(
                    sleepHours: healthNumber(0 ... 120),
                    heartRateVariability: healthLevel(100 ... 1_500),
                    restingHeartRate: healthLevel(400 ... 1_000),
                    respiratoryRate: healthLevel(80 ... 250),
                    oxygenSaturation: healthLevel(880 ... 1_000),
                    wristTemperature: healthLevel(330 ... 380),
                    steps: healthNumber(0 ... 200_000),
                    exerciseMinutes: healthNumber(0 ... 1_200),
                    environmentalAudioExposure: healthNumber(300 ... 1_000),
                    daylightMinutes: healthNumber(0 ... 6_000),
                    caffeine: healthNumber(0 ... 5_000),
                    alcoholicBeverages: healthNumber(0 ... 80),
                    water: healthNumber(0 ... 40_000),
                    menstrualFlowToday: healthGenerator.bernoulli(0.25) ? nil : healthGenerator.bernoulli(0.2),
                    daysSincePeriodStarted: healthNumber(0 ... 600),
                    stateOfMindValence: healthNumber(-10 ... 10),
                    nausea: healthCount(),
                    dizziness: healthCount(),
                    fatigue: healthCount(),
                    appetiteChanges: healthCount(),
                    moodChanges: healthCount()
                )
            }
            func maybe(_ value: Double) -> Double? {
                contextGenerator.bernoulli(0.25) ? nil : value
            }
            func dayLoad() -> CalendarDayLoad? {
                guard !contextGenerator.bernoulli(0.25) else { return nil }
                return CalendarDayLoad(
                    bookedHours: Double(contextGenerator.integer(in: 0 ... 96)) / 4,
                    timedEvents: contextGenerator.integer(in: 0 ... 12),
                    allDayEvents: contextGenerator.integer(in: 0 ... 3)
                )
            }
            func time() -> TrainingExample.TimeFeatures? {
                let hourAngle = Double(contextGenerator.integer(in: 0 ..< 24)) * Double.pi / 12
                let dayAngle = Double(contextGenerator.integer(in: 0 ..< 7)) * 2 * Double.pi / 7
                return contextGenerator.bernoulli(0.25) ? nil : TrainingExample.TimeFeatures(
                    hourSine: sin(hourAngle),
                    hourCosine: cos(hourAngle),
                    weekdaySine: sin(dayAngle),
                    weekdayCosine: cos(dayAngle),
                    isWeekend: contextGenerator.bernoulli(2.0 / 7),
                    isHoliday: contextGenerator.bernoulli(0.25) ? nil : contextGenerator.bernoulli(0.05)
                )
            }
            func daylight() -> TrainingExample.DaylightFeatures? {
                let length = Double(contextGenerator.integer(in: 0 ... 96)) / 4
                return contextGenerator.bernoulli(0.25) ? nil : TrainingExample.DaylightFeatures(
                    dayLengthInHours: length,
                    sunrise: maybe(Double(contextGenerator.integer(in: 0 ... 48)) / 4),
                    sunset: maybe(Double(contextGenerator.integer(in: 48 ... 96)) / 4),
                    isSunUp: contextGenerator.bernoulli(0.5)
                )
            }
            func travel() -> TrainingExample.TravelFeatures {
                TrainingExample.TravelFeatures(
                    timeZoneShiftOverDay: maybe(Double(contextGenerator.integer(in: -48 ... 48)) / 4),
                    timeZoneShiftOverThreeDays: maybe(Double(contextGenerator.integer(in: -48 ... 48)) / 4),
                    elevationChangeOverDay: maybe(Double(contextGenerator.integer(in: -3_000 ... 3_000)))
                )
            }
            func air(scale: Int) -> TrainingExample.AirQualityValueFeatures? {
                guard !airGenerator.bernoulli(0.25) else { return nil }
                let level = Double(airGenerator.integer(in: 0 ... scale)) / 10
                let change = airGenerator.bernoulli(0.25) ? nil : Double(airGenerator.integer(in: -scale ... scale)) / 10
                return TrainingExample.AirQualityValueFeatures(level: level, twentyFourHourChange: change)
            }
            func airQuality() -> TrainingExample.AirQualityFeatures {
                TrainingExample.AirQualityFeatures(
                    pm25: air(scale: 1_000),
                    pm10: air(scale: 2_000),
                    ozone: air(scale: 2_000),
                    nitrogenDioxide: air(scale: 1_000),
                    usAirQualityIndex: air(scale: 3_000),
                    alderPollen: air(scale: 5_000),
                    birchPollen: air(scale: 50_000),
                    grassPollen: air(scale: 5_000),
                    mugwortPollen: air(scale: 1_000),
                    olivePollen: air(scale: 1_000),
                    ragweedPollen: air(scale: 1_000)
                )
            }
            func condition(scale: Int) -> TrainingExample.ConditionFeatures? {
                guard !conditionsGenerator.bernoulli(0.25) else { return nil }
                func change() -> Double? {
                    conditionsGenerator.bernoulli(0.25) ? nil : Double(conditionsGenerator.integer(in: -scale ... scale)) / 10
                }
                return TrainingExample.ConditionFeatures(
                    threeHourChange: change(),
                    sixHourChange: change(),
                    twelveHourChange: change(),
                    twentyFourHourChange: change()
                )
            }
            func precipitation() -> TrainingExample.PrecipitationFeatures? {
                guard !conditionsGenerator.bernoulli(0.25) else { return nil }
                func total() -> Double? {
                    conditionsGenerator.bernoulli(0.25) ? nil : Double(conditionsGenerator.integer(in: 0 ... 1_000)) / 10
                }
                return TrainingExample.PrecipitationFeatures(
                    lastHour: Double(conditionsGenerator.integer(in: 0 ... 200)) / 10,
                    threeHourTotal: total(),
                    sixHourTotal: total(),
                    twelveHourTotal: total(),
                    twentyFourHourTotal: total()
                )
            }
            func conditions() -> TrainingExample.WeatherConditionsFeatures {
                TrainingExample.WeatherConditionsFeatures(
                    temperature: condition(scale: 300),
                    dewPoint: condition(scale: 300),
                    apparentTemperature: condition(scale: 400),
                    relativeHumidity: condition(scale: 1_000),
                    cloudCover: condition(scale: 1_000),
                    windSpeed: condition(scale: 500),
                    windGusts: condition(scale: 1_000),
                    precipitation: precipitation()
                )
            }
            func series(level: Double) -> TrainingExample.SeriesFeatures {
                func change() -> Double? {
                    generator.bernoulli(0.25) ? nil : Double(generator.integer(in: -80 ... 80)) / 10
                }
                return TrainingExample.SeriesFeatures(
                    level: level,
                    rateOfChange: change(),
                    threeHourChange: change(),
                    sixHourChange: change(),
                    twelveHourChange: change(),
                    twentyFourHourChange: change()
                )
            }
            func features() -> TrainingExample.Features {
                let weather = series(level: Double(generator.integer(in: 98_000 ... 104_000)) / 100)
                let barometer = generator.bernoulli(1.0 / 3) ? nil : series(level: Double(generator.integer(in: 85_000 ... 103_000)) / 100)
                // The context's draws in this order, as arguments are evaluated left to right.
                return TrainingExample.Features(
                    weather: weather,
                    barometer: barometer,
                    conditions: conditions(),
                    airQuality: airQuality(),
                    time: time(),
                    daylight: daylight(),
                    travel: travel(),
                    schedule: TrainingExample.ScheduleFeatures(today: dayLoad(), tomorrow: dayLoad()),
                    health: health()
                )
            }
            let examples = (0 ..< generator.integer(in: 0 ... 100)).map { hour in
                TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(), label: generator.bernoulli(0.4))
            }
            let queries = (0 ..< 5).map { _ in
                let query = features()
                guard generator.bernoulli(0.1) else { return query }
                let far = TrainingExample.SeriesFeatures(
                    level: query.weather.level + 200,
                    rateOfChange: query.weather.rateOfChange,
                    threeHourChange: query.weather.threeHourChange,
                    sixHourChange: query.weather.sixHourChange,
                    twelveHourChange: query.weather.twelveHourChange,
                    twentyFourHourChange: query.weather.twentyFourHourChange
                )
                return TrainingExample.Features(
                    weather: far,
                    barometer: query.barometer,
                    conditions: query.conditions,
                    airQuality: query.airQuality,
                    time: query.time,
                    daylight: query.daylight,
                    travel: query.travel,
                    schedule: query.schedule,
                    health: query.health
                )
            }
            let fitSeed = generator.next()
            let withConditions = generator.bernoulli(0.5)
            let featureSet: FeatureSet = withConditions ? .pressureAndConditions : .pressure
            let expected = ReferenceModel.fit(examples, withConditions: withConditions, seed: fitSeed).map { model in queries.map(model.probability) }

            let actual = Result { () throws(LogisticRegression.TrainingError) in
                try LogisticRegression(fitting: examples, featureSet: featureSet, seed: fitSeed)
            }
            .map { sut in queries.map(sut.probability) }

            switch (actual, expected) {
            case (.success(let actual), .success(let expected)):
                #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 1e-9 }, "seed \(seed): \(actual) against \(expected)")
            case (.failure(let actual), .failure(let expected)):
                #expect(actual == expected, "seed \(seed)")
            default:
                Issue.record("seed \(seed): \(actual) against \(expected)")
            }
        }
    }

    @Test("Every probability is between 0 and 1", .tags(.randomized))
    func everyProbabilityIsBetweenZeroAndOne() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let weights = (0 ..< 224).map { _ in generator.uniform(in: -50 ..< 50) }
            let sut = LogisticRegression(
                featureSet: .pressureAndConditions,
                scaler: StandardScaler(
                    means: (0 ..< 112).map { _ in generator.uniform(in: -10 ..< 10) },
                    deviations: (0 ..< 112).map { _ in generator.uniform(in: 0.01 ..< 10) },
                    varies: (0 ..< 224).map { _ in generator.bernoulli(0.9) }
                ),
                weights: weights,
                bias: generator.uniform(in: -50 ..< 50)
            )
            let features = TrainingExample.Features(
                weather: .init(
                    level: generator.uniform(in: 900 ..< 1_100),
                    rateOfChange: generator.uniform(in: -20 ..< 20),
                    threeHourChange: nil,
                    sixHourChange: generator.uniform(in: -20 ..< 20),
                    twelveHourChange: nil,
                    twentyFourHourChange: generator.uniform(in: -20 ..< 20)
                ),
                barometer: generator.bernoulli(0.5) ? nil : .init(
                    level: generator.uniform(in: 800 ..< 1_100),
                    rateOfChange: nil,
                    threeHourChange: generator.uniform(in: -20 ..< 20),
                    sixHourChange: nil,
                    twelveHourChange: generator.uniform(in: -20 ..< 20),
                    twentyFourHourChange: nil
                ),
                conditions: .init(
                    temperature: .init(
                        threeHourChange: generator.uniform(in: -20 ..< 20),
                        sixHourChange: nil,
                        twelveHourChange: generator.uniform(in: -20 ..< 20),
                        twentyFourHourChange: nil
                    ),
                    windGusts: generator.bernoulli(0.5) ? nil : .init(
                        threeHourChange: nil,
                        sixHourChange: generator.uniform(in: -100 ..< 100),
                        twelveHourChange: nil,
                        twentyFourHourChange: generator.uniform(in: -100 ..< 100)
                    ),
                    precipitation: .init(
                        lastHour: generator.uniform(in: 0 ..< 50),
                        threeHourTotal: generator.uniform(in: 0 ..< 150),
                        sixHourTotal: nil,
                        twelveHourTotal: nil,
                        twentyFourHourTotal: generator.uniform(in: 0 ..< 500)
                    )
                )
            )

            let actual = sut.probability(of: features)

            #expect((0 ... 1).contains(actual), "seed \(seed)")
        }
    }
}

/// The model fitted the slow, obvious way, from the algorithm as LogisticRegression documents it:
/// every number written out, Foundation's exponential, and the shuffle as a Fisher–Yates loop.
private struct ReferenceModel {
    let withConditions: Bool
    let means: [Double]
    let deviations: [Double]
    let varies: [Bool]
    let weights: [Double]
    let bias: Double

    static func fit(_ examples: [TrainingExample], withConditions: Bool, seed: UInt64) -> Result<ReferenceModel, LogisticRegression.TrainingError> {
        if examples.isEmpty {
            return .failure(.noExamples)
        }
        let positives = examples.filter(\.label).count
        if positives == 0 || positives == examples.count {
            return .failure(.oneLabel)
        }
        if positives < 24 {
            return .failure(.tooFewMigraineHours)
        }
        let raw = examples.map { numbers(of: $0.features, withConditions: withConditions) }
        let count = withConditions ? 112 : 12
        var means: [Double] = []
        var deviations: [Double] = []
        var varies: [Bool] = []
        var indicatorVaries: [Bool] = []
        for column in 0 ..< count {
            let present = raw.compactMap { $0[column] }
            let mean = mean(of: present)
            let spread = spread(of: present, around: mean)
            means.append(mean)
            deviations.append(spread ?? 1)
            varies.append(spread != nil)
            indicatorVaries.append(!present.isEmpty && present.count < raw.count)
        }
        varies += indicatorVaries
        let rows = raw.map { row(of: $0, means: means, deviations: deviations, varies: varies) }
        let total = Double(examples.count)
        let positiveWeight = total / (2 * Double(positives))
        let negativeWeight = total / (2 * Double(examples.count - positives))
        var generator = Xoshiro256StarStar(seed: seed)
        var order = Array(0 ..< examples.count)
        var weights = Array(repeating: 0.0, count: 2 * count)
        var bias = 0.0
        for pass in 1 ... 30 {
            var offset = order.count - 1
            while offset >= 1 {
                order.swapAt(offset, generator.integer(in: 0 ... offset))
                offset -= 1
            }
            let rate = 0.01 / Double(pass)
            for index in order {
                var score = bias
                for column in 0 ..< 2 * count {
                    score += weights[column] * rows[index][column]
                }
                let probability = 1 / (1 + exp(-score))
                let label = examples[index].label ? 1.0 : 0.0
                let gradient = (examples[index].label ? positiveWeight : negativeWeight) * (probability - label)
                for column in 0 ..< 2 * count {
                    weights[column] -= rate * (gradient * rows[index][column] + 0.001 * weights[column])
                }
                bias -= rate * gradient
            }
        }
        return .success(ReferenceModel(
            withConditions: withConditions, means: means, deviations: deviations, varies: varies, weights: weights, bias: bias
        ))
    }

    func probability(_ features: TrainingExample.Features) -> Double {
        let row = Self.row(of: Self.numbers(of: features, withConditions: withConditions), means: means, deviations: deviations, varies: varies)
        var score = bias
        for column in 0 ..< row.count {
            score += weights[column] * row[column]
        }
        return 1 / (1 + exp(-score))
    }

    private static func mean(of present: [Double]) -> Double {
        guard !present.isEmpty else { return 0 }
        var sum = 0.0
        for number in present {
            sum += number
        }
        return sum / Double(present.count)
    }

    private static func spread(of present: [Double], around mean: Double) -> Double? {
        guard !present.isEmpty else { return nil }
        var squares = 0.0
        for number in present {
            squares += (number - mean) * (number - mean)
        }
        let spread = (squares / Double(present.count)).squareRoot()
        return spread >= 1e-9 * max(1, abs(mean)) ? spread : nil
    }

    private static func numbers(of features: TrainingExample.Features, withConditions: Bool) -> [Double?] {
        let weather = features.weather
        let barometer = features.barometer
        let pressure = [
            weather.level, weather.rateOfChange, weather.threeHourChange,
            weather.sixHourChange, weather.twelveHourChange, weather.twentyFourHourChange,
            barometer?.level, barometer?.rateOfChange, barometer?.threeHourChange,
            barometer?.sixHourChange, barometer?.twelveHourChange, barometer?.twentyFourHourChange
        ]
        guard withConditions else { return pressure }
        let conditions = features.conditions
        let temperature = conditions.temperature
        let dewPoint = conditions.dewPoint
        let apparent = conditions.apparentTemperature
        let humidity = conditions.relativeHumidity
        let cloudCover = conditions.cloudCover
        let wind = conditions.windSpeed
        let gusts = conditions.windGusts
        let precipitation = conditions.precipitation
        return pressure + [
            temperature?.threeHourChange, temperature?.sixHourChange, temperature?.twelveHourChange, temperature?.twentyFourHourChange,
            dewPoint?.threeHourChange, dewPoint?.sixHourChange, dewPoint?.twelveHourChange, dewPoint?.twentyFourHourChange,
            apparent?.threeHourChange, apparent?.sixHourChange, apparent?.twelveHourChange, apparent?.twentyFourHourChange,
            humidity?.threeHourChange, humidity?.sixHourChange, humidity?.twelveHourChange, humidity?.twentyFourHourChange,
            cloudCover?.threeHourChange, cloudCover?.sixHourChange, cloudCover?.twelveHourChange, cloudCover?.twentyFourHourChange,
            wind?.threeHourChange, wind?.sixHourChange, wind?.twelveHourChange, wind?.twentyFourHourChange,
            gusts?.threeHourChange, gusts?.sixHourChange, gusts?.twelveHourChange, gusts?.twentyFourHourChange,
            precipitation?.lastHour, precipitation?.threeHourTotal, precipitation?.sixHourTotal,
            precipitation?.twelveHourTotal, precipitation?.twentyFourHourTotal
        ] + airNumbers(of: features.airQuality) + contextNumbers(of: features) + healthNumbers(of: features.health)
    }

    // Each level's two, the flow as 1 and 0, the counts as numbers, each nil where it is.
    private static func healthNumbers(of health: TrainingExample.HealthFeatures) -> [Double?] {
        let levels = [health.heartRateVariability, health.restingHeartRate, health.respiratoryRate, health.oxygenSaturation, health.wristTemperature]
        var numbers: [Double?] = [health.sleepHours]
        for level in levels {
            numbers.append(level?.level)
            numbers.append(level?.twentyFourHourChange)
        }
        numbers += [
            health.steps, health.exerciseMinutes, health.environmentalAudioExposure, health.daylightMinutes,
            health.caffeine, health.alcoholicBeverages, health.water,
            health.menstrualFlowToday.map { $0 ? 1 : 0 }, health.daysSincePeriodStarted, health.stateOfMindValence
        ]
        numbers += [health.nausea, health.dizziness, health.fatigue, health.appetiteChanges, health.moodChanges].map { $0.map(Double.init) }
        return numbers
    }

    // The shifts by their size, the booleans as 1 and 0, each part's numbers nil where it is.
    private static func contextNumbers(of features: TrainingExample.Features) -> [Double?] {
        let time = features.time
        let daylight = features.daylight
        let travel = features.travel
        let today = features.schedule.today
        let tomorrow = features.schedule.tomorrow
        func number(_ value: Bool?) -> Double? {
            value.map { $0 ? 1 : 0 }
        }
        return [
            time?.hourSine, time?.hourCosine, time?.weekdaySine, time?.weekdayCosine, number(time?.isWeekend), number(time?.isHoliday ?? nil),
            daylight?.dayLengthInHours, daylight?.sunrise ?? nil, daylight?.sunset ?? nil, number(daylight?.isSunUp),
            travel.timeZoneShiftOverDay.map { abs($0) }, travel.timeZoneShiftOverThreeDays.map { abs($0) }, travel.elevationChangeOverDay,
            today?.bookedHours, today.map { Double($0.timedEvents) }, today.map { Double($0.allDayEvents) },
            tomorrow?.bookedHours, tomorrow.map { Double($0.timedEvents) }, tomorrow.map { Double($0.allDayEvents) }
        ]
    }

    private static func airNumbers(of air: TrainingExample.AirQualityFeatures) -> [Double?] {
        let values = [
            air.pm25, air.pm10, air.ozone, air.nitrogenDioxide, air.usAirQualityIndex, air.alderPollen, air.birchPollen,
            air.grassPollen, air.mugwortPollen, air.olivePollen, air.ragweedPollen
        ]
        var numbers: [Double?] = []
        for value in values {
            numbers.append(value?.level)
            numbers.append(value?.twentyFourHourChange)
        }
        return numbers
    }

    private static func row(of numbers: [Double?], means: [Double], deviations: [Double], varies: [Bool]) -> [Double] {
        var row: [Double] = []
        for column in 0 ..< numbers.count {
            if let number = numbers[column], varies[column] {
                let scaled = (number - means[column]) / deviations[column]
                row.append(scaled > 5 ? 5 : scaled < -5 ? -5 : scaled)
            } else {
                row.append(0)
            }
        }
        for column in 0 ..< numbers.count {
            row.append(numbers[column] == nil && varies[numbers.count + column] ? 1 : 0)
        }
        return row
    }
}
