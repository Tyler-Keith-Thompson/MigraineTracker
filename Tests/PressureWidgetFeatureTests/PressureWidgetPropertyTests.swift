// Property tests against naive references for the complications: for any report and any moment, the
// label says how old the report is exactly when it is more than three hours old, and shows the risk
// on the circular face otherwise, as a direct comparison of the times would; and the timeline holds
// the moment the report grows old exactly when that moment is still to come. Each test is
// self-contained; see the example-based suites beside this one.

import Foundation
import Generators
import MigraineLog
import MigrainePrediction
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import WatchTransfer
@testable import PressureWidgetFeature

@Suite("PressureWidgetFeature: properties")
struct PressureWidgetPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Ages are drawn
    // within two days either side of the threshold, so both sides and the threshold itself come up.
    @Test("The faces say how old a report is exactly when it is old", .tags(.randomized))
    func theFacesSayHowOldAReportIsExactlyWhenItIsOld() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let age = generator.bernoulli(0.2) ? 3 * 3_600 + Double(generator.integer(in: -1 ... 1)) : generator.uniform(in: 0 ..< 2 * 86_400)
            let risk = generator.element(in: [RiskLevel?.none, .low, .moderate, .high]) ?? nil
            let report = PressureReport(
                pressure: Measurement(value: generator.uniform(in: 950 ..< 1_050), unit: .hectopascals),
                timestamp: now.addingTimeInterval(-age),
                threeHourChange: generator.bernoulli(0.5) ? Measurement(value: generator.uniform(in: -5 ..< 5), unit: .hectopascals) : nil,
                unit: generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury,
                risk: risk
            )
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let expectedOld = age > 3 * 3_600
            let expectedRisk = risk.map { "\(String(describing: $0).capitalized) risk" }
            let expectedCaption = risk == .moderate ? "Moderate" : expectedRisk

            let actual = PressureWidgetLabel(PressureWidgetEntry(date: now, report: report), locale: Locale(identifier: "en_US"), calendar: calendar)

            #expect((actual.age != nil) == expectedOld, "seed \(seed)")
            #expect((actual.faceSymbolName == "clock") == expectedOld, "seed \(seed)")
            #expect(actual.risk == expectedRisk, "seed \(seed)")
            #expect(expectedOld || risk == nil || actual.faceCaption == expectedCaption, "seed \(seed)")
        }
    }

    // Same seeding as above.
    @Test("The timeline holds the moment a report grows old exactly when it is to come", .tags(.randomized))
    func theTimelineHoldsTheMomentAReportGrowsOldExactlyWhenItIsToCome() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let age = generator.bernoulli(0.2) ? 3 * 3_600 + Double(generator.integer(in: -1 ... 1)) : generator.uniform(in: -3_600 ..< 2 * 86_400)
            let report = PressureReport(
                pressure: Measurement(value: generator.uniform(in: 950 ..< 1_050), unit: .hectopascals),
                timestamp: now.addingTimeInterval(-age),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let old = report.timestamp.addingTimeInterval(3 * 3_600 + 1)
            let expectedDates = old > now ? [now, old] : [now]

            let actual = PressureWidgetProvider.timeline(for: .report(report), at: now)

            #expect(actual.entries.map(\.date) == expectedDates, "seed \(seed)")
            #expect(actual.entries.allSatisfy { $0.report == report }, "seed \(seed)")
            #expect(actual.entries.last?.isStale == true || expectedDates.count == 1, "seed \(seed)")
        }
    }

    // The iPhone pushes a report to the face only when it changes what the face draws
    // (WatchTransfer's PressureReport.changesComplications(showing:at:)); the reference is the label
    // itself. Changes are drawn in hundredths near zero and near the trend's bands, so two often round
    // alike. Same seeding as above.
    @Test("A report changes the face exactly when its label differs", .tags(.randomized))
    func aReportChangesTheFaceExactlyWhenItsLabelDiffers() async throws {
        // A named kind spoken as the headache is, beside one that isn't.
        let kinds: [PainKind] = [
            .migraine, .headache, .jointPain(nil), .other(name: try PainName("headache")), .other(name: try PainName("sinus pain"))
        ]
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 400, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let middle = Double(generator.integer(in: -2 ... 1))
            func report() -> PressureReport {
                PressureReport(
                    pressure: Measurement(value: generator.uniform(in: 950 ..< 1_050), unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-generator.uniform(in: 0 ..< 3 * 3_600)),
                    threeHourChange: generator.bernoulli(0.8)
                        ? Measurement(value: middle + Double(generator.integer(in: -8 ... 8)) / 100, unit: .hectopascals) : nil,
                    unit: generator.bernoulli(0.7) ? .hectopascals : .inchesOfMercury,
                    risk: generator.bernoulli(0.3) ? nil : generator.bernoulli(0.7) ? .low : .high,
                    mainKind: generator.bernoulli(0.6) ? .migraine : generator.element(in: kinds) ?? .migraine
                )
            }
            let shown = report()
            let sut = report()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let labels = [shown, sut].map { report in
                PressureWidgetLabel(PressureWidgetEntry(date: now, report: report), locale: Locale(identifier: "en_US"), calendar: calendar)
            }
            let expected = labels[0] != labels[1]

            let actual = sut.changesComplications(showing: shown, at: now)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
