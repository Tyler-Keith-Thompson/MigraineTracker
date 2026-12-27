import Afluent
import AfluentTesting
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import RiskWords
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import MigrainePrediction

// The offer of a notification under a high risk once the person has answered: allowed, refused, and
// not asked at all, each on its own as HomeViewRiskSnapshotTests.swift draws the risk's states.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewNotificationAnswerSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func theOfferOnceAnswered(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        let states: [String: MigraineRiskView] = [
            "offerAllowed": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .allowed("Headfront will ask how you are when your risk is high."),
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "offerRefused": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .refused(
                    "Notifications are off for Headfront. Turn them on in your iPhone's Settings to be asked when your risk is high."
                ),
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "offerFailed": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .failed("That didn't work. Try again."),
                isUpdating: false,
                inFull: false
            ) {} dismiss: {}
        ]

        for name in states.keys.sorted() {
            let sut = try #require(states[name])
                .frame(width: 358)
                .padding(16)
                .background(Color(uiColor: .systemBackground))
                .environment(\.colorScheme, colorScheme)
                .environment(\.dynamicTypeSize, dynamicTypeSize)

            assertBazelSnapshot(
                of: sut,
                as: .image(
                    perceptualPrecision: 0.98,
                    layout: .sizeThatFits,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(name)-\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}
