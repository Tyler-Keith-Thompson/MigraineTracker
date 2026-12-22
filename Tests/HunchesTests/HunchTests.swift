import Foundation
import Hunches
import MigraineLog
import Testing

struct HunchTests {
    @Test func aHunchKeepsItsConditionsKindsAndIdentifier() throws {
        let id = UUID()
        let conditions = [
            try HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            try HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1),
            try HunchCondition(series: .relativeHumidity, measure: .sixHourChange, direction: .atOrAbove, threshold: 20)
        ]
        let kinds = PainKindFilter.only(PainKind.migraine.category)

        let sut = try Hunch(id: id, kinds: kinds, conditions: conditions)

        #expect(sut.id == id)
        #expect(sut.kinds == kinds)
        #expect(sut.conditions == conditions)
    }

    @Test func aHunchIsAboutEveryKindUnlessGivenOne() throws {
        let condition = try HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)
        let expected = PainKindFilter.all

        let actual = try Hunch(conditions: [condition]).kinds

        #expect(actual == expected)
    }

    @Test func aHunchWithNoConditionsThrowsNoConditions() {
        let expected = InvalidHunch.noConditions

        #expect(throws: expected) { try Hunch(conditions: []) }
    }

    @Test func aHunchWithFourConditionsThrowsTooManyConditions() throws {
        let condition = try HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)
        let conditions = Array(repeating: condition, count: 4)
        let expected = InvalidHunch.tooManyConditions

        #expect(throws: expected) { try Hunch(conditions: conditions) }
    }

    @Test func aHunchTakesThreeConditionsAtMost() throws {
        let condition = try HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)
        let conditions = Array(repeating: condition, count: Hunch.maximumConditionCount)
        let expected = 3

        let actual = try Hunch(conditions: conditions).conditions.count

        #expect(actual == expected)
    }

    @Test func twoHunchesAreDifferentUnlessGivenOneIdentifier() throws {
        let condition = try HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)

        let first = try Hunch(conditions: [condition])
        let second = try Hunch(conditions: [condition])

        #expect(first != second)
    }
}
