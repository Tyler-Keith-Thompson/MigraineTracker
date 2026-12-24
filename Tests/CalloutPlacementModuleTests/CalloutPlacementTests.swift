import CalloutPlacementModule
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// Where the moment's callout stands over a chart's plot: hand-worked cases, the edges of each
// range, then properties against a naive reference: flush with the far edge, the less of the widest
// and 0.6 of the plot.
struct CalloutPlacementTests {
    @Test func aMomentNearTheTrailingEdgeSendsTheCalloutToTheLeadingEdgeAtSixTenthsOfThePlot() {
        let plot: ClosedRange<CGFloat> = 0 ... 350
        let expectedSide = CalloutPlacement.Side.leading
        let expectedWidth: CGFloat = 210
        let expectedLeadingEdge: CGFloat = 0

        let sut = CalloutPlacement(selection: 340, plot: plot, maxWidth: 288)

        #expect(sut.side == expectedSide)
        #expect(sut.width == expectedWidth)
        #expect(sut.leadingEdge == expectedLeadingEdge)
    }

    @Test func aMomentNearTheLeadingEdgeSendsTheCalloutToTheTrailingEdge() {
        let plot: ClosedRange<CGFloat> = 20 ... 370
        let expectedSide = CalloutPlacement.Side.trailing
        let expectedWidth: CGFloat = 210
        let expectedLeadingEdge: CGFloat = 160

        let sut = CalloutPlacement(selection: 50, plot: plot, maxWidth: 288)

        #expect(sut.side == expectedSide)
        #expect(sut.width == expectedWidth)
        #expect(sut.leadingEdge == expectedLeadingEdge)
    }

    @Test func aWidePlotHoldsTheCalloutToItsWidest() {
        let plot: ClosedRange<CGFloat> = 0 ... 800
        let expectedWidth: CGFloat = 288
        let expectedLeadingEdge: CGFloat = 512

        let sut = CalloutPlacement(selection: 100, plot: plot, maxWidth: 288)

        #expect(sut.width == expectedWidth)
        #expect(sut.leadingEdge == expectedLeadingEdge)
    }

    @Test func aMomentExactlyInTheMiddleSendsTheCalloutToTheLeadingEdge() {
        let plot: ClosedRange<CGFloat> = 0 ... 300
        let expectedSide = CalloutPlacement.Side.leading
        let expectedWidth: CGFloat = 180

        let sut = CalloutPlacement(selection: 150, plot: plot, maxWidth: 288)

        #expect(sut.side == expectedSide)
        #expect(sut.width == expectedWidth)
    }

    @Test func aMomentJustBeforeTheMiddleSendsTheCalloutToTheTrailingEdge() {
        let plot: ClosedRange<CGFloat> = 0 ... 300
        let expectedSide = CalloutPlacement.Side.trailing
        let expectedWidth: CGFloat = 180

        let sut = CalloutPlacement(selection: 149.5, plot: plot, maxWidth: 288)

        #expect(sut.side == expectedSide)
        #expect(sut.width == expectedWidth)
    }

    @Test func aRuleOffThePlotCountsAsAtItsNearestEdge() {
        let plot: ClosedRange<CGFloat> = 0 ... 300
        let expectedBeyond = CalloutPlacement(selection: 300, plot: plot, maxWidth: 288)
        let expectedBefore = CalloutPlacement(selection: 0, plot: plot, maxWidth: 288)

        let actualBeyond = CalloutPlacement(selection: 420, plot: plot, maxWidth: 288)
        let actualBefore = CalloutPlacement(selection: -40, plot: plot, maxWidth: 288)

        #expect(actualBeyond == expectedBeyond)
        #expect(actualBefore == expectedBefore)
    }

    @Test func aNegativeWidestLeavesNoWidth() {
        let plot: ClosedRange<CGFloat> = 0 ... 300
        let expectedWidth: CGFloat = 0

        let sut = CalloutPlacement(selection: 160, plot: plot, maxWidth: -10)

        #expect(sut.width == expectedWidth)
    }

    @Test func anUnknownRuleStandsAtTheLeadingEdge() {
        let plot: ClosedRange<CGFloat> = 40 ... 340
        let expectedSide = CalloutPlacement.Side.leading
        let expectedWidth: CGFloat = 180
        let expectedLeadingEdge: CGFloat = 40

        let sut = CalloutPlacement(selection: nil, plot: plot, maxWidth: 288)

        #expect(sut.side == expectedSide)
        #expect(sut.width == expectedWidth)
        #expect(sut.leadingEdge == expectedLeadingEdge)
    }

    @Test func aSpanningCalloutTakesThePlotFromItsLeadingEdge() {
        let plot: ClosedRange<CGFloat> = 40 ... 340
        let expectedSide = CalloutPlacement.Side.leading
        let expectedWidth: CGFloat = 300
        let expectedLeadingEdge: CGFloat = 40

        let sut = CalloutPlacement.spanning(plot)

        #expect(sut.side == expectedSide)
        #expect(sut.width == expectedWidth)
        #expect(sut.leadingEdge == expectedLeadingEdge)
    }

    @Test func aPhonesPlotIsCompactAndAWidePlotIsNot() {
        let expectedPhone = true
        let expectedJustUnder = true
        let expectedJustOver = false
        let expectedIPad = false

        let actualPhone = CalloutPlacement.isCompact(plotWidth: 330, maxWidth: 288)
        let actualJustUnder = CalloutPlacement.isCompact(plotWidth: 479, maxWidth: 288)
        let actualJustOver = CalloutPlacement.isCompact(plotWidth: 481, maxWidth: 288)
        let actualIPad = CalloutPlacement.isCompact(plotWidth: 900, maxWidth: 288)

        #expect(actualPhone == expectedPhone)
        #expect(actualJustUnder == expectedJustUnder)
        #expect(actualJustOver == expectedJustOver)
        #expect(actualIPad == expectedIPad)
    }

    @Test func everyRuleInOneHalfGivesTheCalloutTheSameWidthAndPlace() {
        let plot: ClosedRange<CGFloat> = 30 ... 370
        let maxWidth: CGFloat = 288
        let leadingHalf: [CGFloat] = [30, 31, 90, 150, 199.5]
        let trailingHalf: [CGFloat] = [200, 201, 260, 330, 370]
        let expectedTrailingSide = [CalloutPlacement.Side.trailing]
        let expectedLeadingSide = [CalloutPlacement.Side.leading]
        let expectedWidth: [CGFloat] = [204]
        let expectedTrailingX: [CGFloat] = [166]
        let expectedLeadingX: [CGFloat] = [30]

        let forLeadingHalf = leadingHalf.map { CalloutPlacement(selection: $0, plot: plot, maxWidth: maxWidth) }
        let forTrailingHalf = trailingHalf.map { CalloutPlacement(selection: $0, plot: plot, maxWidth: maxWidth) }

        #expect(Array(Set(forLeadingHalf.map(\.side))) == expectedTrailingSide)
        #expect(Array(Set(forTrailingHalf.map(\.side))) == expectedLeadingSide)
        #expect(Array(Set(forLeadingHalf.map(\.width))) == expectedWidth)
        #expect(Array(Set(forTrailingHalf.map(\.width))) == expectedWidth)
        #expect(Array(Set(forLeadingHalf.map(\.leadingEdge))) == expectedTrailingX)
        #expect(Array(Set(forTrailingHalf.map(\.leadingEdge))) == expectedLeadingX)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("Any callout stands flush with the far edge, one width, clear of a rule farther than it", .tags(.randomized))
    func anyPlacementKeepsTheCalloutOffTheRule() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let lower = CGFloat(generator.integer(in: 0 ... 100))
            let upper = lower + CGFloat(generator.integer(in: 1 ... 900))
            let selection = CGFloat(generator.integer(in: -100 ... 1_100))
            let maxWidth = CGFloat(generator.integer(in: 0 ... 400))
            let gap = CGFloat(generator.integer(in: 0 ... 40))
            let rule = min(max(selection, lower), upper)
            // The naive reference: the less of the widest and 0.6 of the plot, on the side with the
            // rule in the other half.
            let inTrailingHalf = rule * 2 >= lower + upper
            let expectedWidth = min(maxWidth, (upper - lower) * 0.6)
            let expectedCompact = (upper - lower) * 0.6 < maxWidth

            let sut = CalloutPlacement(selection: selection, plot: lower ... upper, maxWidth: maxWidth)

            let leading = sut.leadingEdge
            let farEdge = inTrailingHalf ? lower : upper
            #expect(abs(sut.width - expectedWidth) < 1e-9, "seed \(seed)")
            #expect(sut.side == (inTrailingHalf ? .leading : .trailing), "seed \(seed)")
            #expect(CalloutPlacement.isCompact(plotWidth: upper - lower, maxWidth: maxWidth) == expectedCompact, "seed \(seed)")
            #expect(abs(leading - lower) < 1e-9 || abs(leading + sut.width - upper) < 1e-9, "seed \(seed)")
            #expect(leading >= lower - 1e-9 && leading + sut.width <= upper + 1e-9, "seed \(seed)")
            if abs(rule - farEdge) > sut.width + gap {
                #expect(leading + sut.width <= rule - gap + 1e-9 || leading >= rule + gap - 1e-9, "seed \(seed)")
            }
        }
    }

    @Test("Any two rules place a callout as wide, and alike within a half", .tags(.randomized))
    func anyTwoRulesInOneHalfPlaceTheCalloutAlike() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let lower = CGFloat(generator.integer(in: 0 ... 100))
            let upper = lower + CGFloat(generator.integer(in: 2 ... 900))
            let middle = (lower + upper) / 2
            let maxWidth = CGFloat(generator.integer(in: 0 ... 400))
            let inTrailingHalf = generator.bernoulli(0.5)
            let half = inTrailingHalf ? Double(middle) ..< Double(upper) : Double(lower) ..< Double(middle)
            let first = CGFloat(generator.uniform(in: half))
            let second = CGFloat(generator.uniform(in: half))
            let elsewhere = CGFloat(generator.uniform(in: Double(lower) ..< Double(upper)))

            let one = CalloutPlacement(selection: first, plot: lower ... upper, maxWidth: maxWidth)
            let other = CalloutPlacement(selection: second, plot: lower ... upper, maxWidth: maxWidth)
            let anywhere = CalloutPlacement(selection: elsewhere, plot: lower ... upper, maxWidth: maxWidth)

            #expect(one == other, "seed \(seed)")
            #expect(one.leadingEdge == other.leadingEdge, "seed \(seed)")
            #expect(one.width == anywhere.width, "seed \(seed)")
        }
    }
}
