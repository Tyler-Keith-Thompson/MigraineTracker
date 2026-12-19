// The Benjamini-Hochberg procedure on hand-worked p-values. Each test is self-contained; see
// BenjaminiHochbergPropertyTests.swift for any p-values against a naive reference.

import Testing
@testable import InsightsModule

@Suite("InsightsModule: Benjamini-Hochberg")
struct BenjaminiHochbergTests {
    // Sorted, 0.01, 0.03 and 0.04 are under 1/4, 2/4 and 3/4 of 0.1; 0.2 is over 4/4 of it.
    @Test func theSmallestPValuesUnderTheirStepAreDiscoveries() {
        let pValues = [0.01, 0.04, 0.03, 0.2]
        let expected = [true, true, true, false]

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }

    // Step-up: 0.06 is over its own step (0.05), yet a discovery, since 0.07 is under the second.
    @Test func aPValueOverItsStepIsADiscoveryWhenALargerOnePasses() {
        let pValues = [0.07, 0.06]
        let expected = [true, true]

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }

    @Test func noPValueUnderItsStepMakesNoDiscovery() {
        let pValues = [0.06, 0.2, 0.5]
        let expected = [false, false, false]

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }

    @Test func noPValuesMakeNoDiscoveries() {
        let pValues: [Double] = []
        let expected: [Bool] = []

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }

    // One test's step is the rate itself, and a p-value at it passes.
    @Test func onePValueAtTheRateIsADiscovery() {
        let pValues = [0.1]
        let expected = [true]

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }

    @Test func onePValueJustOverTheRateIsNot() {
        let pValues = [0.100_001]
        let expected = [false]

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }

    // Two equal p-values at the second step both pass, whichever the sort puts first.
    @Test func tiedPValuesAreDiscoveriesTogether() {
        let pValues = [0.2, 0.05, 0.05]
        let expected = [false, true, true]

        let actual = BenjaminiHochberg.discoveries(in: pValues, rate: 0.1)

        #expect(actual == expected)
    }
}
