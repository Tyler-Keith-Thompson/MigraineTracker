import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

// Weather the history never held widens the posterior's interval, and the probit-moderated mean of
// a wide interval leans toward even odds whichever way the weights point. The level reads the
// posterior's median instead, σ(μ), so weather that every prior calls protective doesn't read as a
// raised risk only because it is unfamiliar.
@Suite
struct UnfamiliarWeatherTests {
    // A month of hours whose pressure and forecast wander a few hectopascals, one migraine at hour
    // 200. Then an hour five deviations out on every pressure column the model weighs, each a rise:
    // the priors of the falls (FeaturePrior) say a rise is protective, so μ is below the person's
    // usual log odds, but the interval is wide enough that its moderated mean stands at more than twice their odds.
    @Test func weatherFiveDeviationsOutThatThePriorsCallProtectiveIsLowNotModerate() throws {
        func wave(_ hour: Int, _ length: Double, _ size: Double) -> Double {
            size * sin(Double(hour) * 2 * Double.pi / length)
        }
        func features(_ hour: Int) -> TrainingExample.Features {
            TrainingExample.Features(
                weather: .init(
                    level: 1_013 + wave(hour, 97, 4),
                    rateOfChange: wave(hour, 7, 0.3),
                    threeHourChange: wave(hour, 13, 1),
                    sixHourChange: wave(hour, 17, 1.5),
                    twelveHourChange: wave(hour, 23, 2),
                    twentyFourHourChange: wave(hour, 29, 3)
                ),
                barometer: nil,
                forecast: .init(
                    pressure: .init(sixHourChange: wave(hour, 31, 1.5), twelveHourChange: wave(hour, 37, 2), twentyFourHourChange: wave(hour, 41, 3)),
                    pressureLow: .init(change: -abs(wave(hour, 43, 3)), hoursToLow: 12)
                )
            )
        }
        let examples = (0 ..< 720).map { hour in
            TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(hour), label: hour >= 176 && hour < 200)
        }
        let sut = try BayesianLogisticRegression(fitting: examples, featureSet: .pressure)
        let unfamiliar = TrainingExample.Features(
            weather: .init(level: 1_060, rateOfChange: 10, threeHourChange: 30, sixHourChange: 40, twelveHourChange: 50, twentyFourHourChange: 60),
            barometer: nil,
            forecast: .init(
                pressure: .init(sixHourChange: 40, twelveHourChange: 50, twentyFourHourChange: 60),
                pressureLow: .init(change: 0, hoursToLow: 0)
            )
        )
        let expected = RiskLevel.low

        let actual = sut.risk(of: unfamiliar, migrainesLogged: 1)

        #expect(actual.level == expected)
        // The moderated mean alone would have called it raised: the case this pins.
        #expect(RiskLevel(probability: actual.probability, usualProbability: actual.usualProbability) == .moderate)
    }
}
