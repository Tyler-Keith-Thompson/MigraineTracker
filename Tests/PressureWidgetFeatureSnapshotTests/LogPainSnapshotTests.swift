import BazelSnapshotTesting
import Foundation
import MigraineLog
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import PressureWidgetFeature

// The log widget's face, drawn as PressureWidgetSnapshotTests draws the rectangular one: 194 by 80.5
// points, the size asked of it on a 46 mm Apple Watch Series 11, and 153 by 69.5 on a 40 mm SE 3 for the
// longest words. Times are in US English in UTC; 1_797_435_840 is 2026-12-16 15:44 UTC.
@MainActor
@Suite(.serialized)
struct LogPainSnapshotTests {
    /// The faces drawn, each named in its image.
    enum Face: String, CaseIterable {
        case button, longButton, unsaved, logged, longLogged, unreadable

        var face: LogPainFace {
            let start = Date(timeIntervalSince1970: 1_797_435_840)
            return switch self {
            case .button: .button(.migraine, wasUnsaved: false)
            case .longButton: .button(.jointPain(.knees), wasUnsaved: false)
            case .unsaved: .button(.jointPain(.knees), wasUnsaved: true)
            case .logged: .logged(MigraineEntry(start: start, kind: .migraine))
            case .longLogged: .logged(MigraineEntry(start: start, kind: .jointPain(.knees)))
            case .unreadable: .unreadable
            }
        }
    }

    @Test(arguments: Face.allCases, [DynamicTypeSize.xSmall, .accessibility5])
    func logFace(face: Face, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt

        for colorScheme in [ColorScheme.light, .dark] {
            for (width, height) in [(194.0, 80.5), (153.0, 69.5)] {
                let sut = LogPainView(face: face.face)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.calendar, calendar)
                    .frame(width: width, height: height)
                    .background(Color(uiColor: .systemBackground))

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
                    named: "\(face.rawValue)-\(colorScheme)-\(dynamicTypeSize)-\(Int(width))"
                )
            }
        }
    }
}
