import Foundation
import Testing
@testable import UsageAnalytics

@Suite
struct MonotonicTimestampsTests {
    @Test func eachTimestampIsLaterThanTheOneBefore() {
        let sut = MonotonicTimestamps()

        let actual = (0 ..< 1_000).map { _ in sut.next() }

        #expect(zip(actual, actual.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func noTimestampIsAtOrBeforeTheFloorEvenWhenTheClockIs() {
        let floor = Date.now.addingTimeInterval(3_600)
        let sut = MonotonicTimestamps(after: floor)

        let first = sut.next()
        let second = sut.next()

        #expect(first > floor)
        #expect(second > first)
        #expect(second < floor.addingTimeInterval(1))
    }

    @Test func aTimestampIsTheClocksTimeWhenItIsLater() {
        let before = Date.now
        let sut = MonotonicTimestamps(after: .distantPast)

        let actual = sut.next()

        #expect(actual >= before)
        #expect(actual <= Date.now)
    }
}
