import BazelSnapshotTesting
import Foundation
import MigrainePrediction
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import WatchTransfer
@testable import PressureWidgetFeature

// The circular, rectangular and inline faces, drawn in the iOS simulator, as swift-snapshot-testing
// draws no images on watchOS: a fresh report with a high risk, a report four hours old, and none yet,
// and on the circular face also one with a low risk, one with a moderate risk, one with none, and one
// with neither a risk nor a trend; each in light and dark, at the smallest text size and the largest
// accessibility one. The circular face's high risk comes with a rising trend, so its color is the
// risk's. Each face is drawn over the background of its color scheme.
//
// Gray covers all but the circular face's circle, where the watch shows nothing, so a letter past the
// edge is missing from the image. (Clipped to the circle, the larger symbols come out white:
// tools/snapshots says why.) It is drawn at both ends of the sizes the watch simulator's Siri Modular face
// asks of it: 42 points across on the smallest supported watch (Apple Watch SE 3, 40 mm) and 51 on the
// largest (Apple Watch Ultra 3, 49 mm).
//
// The rectangular face is drawn at the size asked of it on a 46 mm Apple Watch Series 11, 194 by 80.5
// points. The inline face takes a line as wide, 20 points high.
// Each sets the color scheme and the text size, or the image takes the simulator's own settings.
// Every entry is for 2026-12-15T15:00Z, 1_797_346_800, in US English in UTC; PressureFaceViewTests pins
// the corner face, the watch's alone, in the watch simulator.
@MainActor
@Suite(.serialized)
struct PressureWidgetSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFace(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: 1.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFaceOfALowRisk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: 1.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .low
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFaceOfAModerateRisk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: 1.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .moderate
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFaceWithoutARiskOrATrend(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: nil,
            unit: .hectopascals
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFaceWithoutARisk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFaceOfAnOldReport(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 4 * 3_600),
            threeHourChange: Measurement(value: 1.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .moderate
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func circularFaceBeforeAnyReport(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: nil)
        let label = PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar)

        for diameter in [42, 51] {
            let sut = PressureCircularView(label: label)
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .background(Color(uiColor: .systemBackground))
                .overlay {
                    Rectangle().subtracting(Circle()).fill(Color.gray)
                }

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
                named: "\(colorScheme)-\(dynamicTypeSize)-\(diameter)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func rectangularFace(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let sut = PressureRectangularView(label: PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar))
            .frame(width: 194, height: 80.5)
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
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func rectangularFaceOfAnOldReport(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 4 * 3_600),
            threeHourChange: Measurement(value: 1.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .moderate
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let sut = PressureRectangularView(label: PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar))
            .frame(width: 194, height: 80.5)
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
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func rectangularFaceBeforeAnyReport(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: nil)
        let sut = PressureRectangularView(label: PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar))
            .frame(width: 194, height: 80.5)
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
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func inlineFace(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
            threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .high
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let sut = PressureInlineView(label: PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar))
            .frame(width: 194, height: 20)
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
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func inlineFaceOfAnOldReport(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 4 * 3_600),
            threeHourChange: Measurement(value: 1.4, unit: .hectopascals),
            unit: .hectopascals,
            risk: .moderate
        )
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)
        let sut = PressureInlineView(label: PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar))
            .frame(width: 194, height: 20)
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
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func inlineFaceBeforeAnyReport(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let entry = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: nil)
        let sut = PressureInlineView(label: PressureWidgetLabel(entry, locale: Locale(identifier: "en_US"), calendar: calendar))
            .frame(width: 194, height: 20)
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
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }
}
