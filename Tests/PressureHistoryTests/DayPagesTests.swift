import Testing
@testable import PressureHistory

// How a range read and a compaction walk the hour index: a day of hours a page, from the next hour
// anything is filed in. The lookups stand in for the store's index, each answering from a set of
// filed hours, so the pages are pinned without a store.
@Suite(.timeLimit(.minutes(1)))
struct DayPagesTests {
    @Test func nothingFiledVisitsNoPage() async throws {
        let filed: [Int] = []
        let expected: [ClosedRange<Int>] = []

        let actual = try await DayPages.visit(0 ... 100, firstFiledHour: { hours in filed.filter(hours.contains).min() }, page: { $0 })

        #expect(actual == expected)
    }

    @Test func oneFiledHourIsOnePageFromItToADayOn() async throws {
        let filed = [10]
        let expected = [10 ... 33]

        let actual = try await DayPages.visit(0 ... 100, firstFiledHour: { hours in filed.filter(hours.contains).min() }, page: { $0 })

        #expect(actual == expected)
    }

    @Test func pagesFollowOneAnotherADayEach() async throws {
        let filed = [0, 23, 24, 47, 48]
        let expected = [0 ... 23, 24 ... 47, 48 ... 71]

        let actual = try await DayPages.visit(0 ... 100, firstFiledHour: { hours in filed.filter(hours.contains).min() }, page: { $0 })

        #expect(actual == expected)
    }

    @Test func emptyDaysAreSkippedToTheNextFiledHour() async throws {
        let filed = [5, 1_000]
        let expected = [5 ... 28, 1_000 ... 1_023]

        let actual = try await DayPages.visit(0 ... 2_000, firstFiledHour: { hours in filed.filter(hours.contains).min() }, page: { $0 })

        #expect(actual == expected)
    }

    @Test func theLastPageEndsWithTheRange() async throws {
        let filed = [90, 99, 100]
        let expected = [90 ... 100]

        let actual = try await DayPages.visit(0 ... 100, firstFiledHour: { hours in filed.filter(hours.contains).min() }, page: { $0 })

        #expect(actual == expected)
    }

    @Test func aRangeOfOneHourIsOnePage() async throws {
        let filed = [7]
        let expected = [7 ... 7]

        let actual = try await DayPages.visit(7 ... 7, firstFiledHour: { hours in filed.filter(hours.contains).min() }, page: { $0 })

        #expect(actual == expected)
    }

    @Test func hoursOutsideTheRangeAreNotVisited() async throws {
        let filed = [-5, 3, 200]
        let expected = [3 ... 26]
        var asked: [ClosedRange<Int>] = []

        let actual = try await DayPages.visit(
            0 ... 100,
            firstFiledHour: { hours in
                asked.append(hours)
                return filed.filter(hours.contains).min()
            },
            page: { $0 }
        )

        #expect(actual == expected)
        #expect(asked == [0 ... 100, 27 ... 100])
    }

    // Hours at Int's ends come from clamped dates; the page arithmetic doesn't overflow there.
    @Test func hoursAtIntsEndsArePagedWithoutOverflow() async throws {
        let filed = [Int.min, Int.max]
        let expected = [Int.min ... Int.min + 23, Int.max ... Int.max]

        let actual = try await DayPages.visit(
            Int.min ... Int.max,
            firstFiledHour: { hours in filed.filter(hours.contains).min() },
            page: { $0 }
        )

        #expect(actual == expected)
    }

    @Test func aPageThatThrowsEndsTheWalkWithItsError() async throws {
        struct Failure: Error, Equatable {}
        let filed = [0, 24, 48]
        var visited: [ClosedRange<Int>] = []

        await #expect(throws: Failure()) {
            _ = try await DayPages.visit(
                0 ... 100,
                firstFiledHour: { hours in filed.filter(hours.contains).min() },
                page: { hours in
                    visited.append(hours)
                    if hours.lowerBound == 24 { throw Failure() }
                }
            )
        }
        #expect(visited == [0 ... 23, 24 ... 47])
    }

    // The first page cancels the task it runs in, as a caller leaving mid-read does; the walk
    // stops before the next page rather than reading the rest.
    @Test func aWalkCancelledDuringAPageStopsBeforeTheNext() async throws {
        let filed = [0, 24, 48, 72]
        let expected = [0 ... 23]

        let walk = Task {
            var visited: [ClosedRange<Int>] = []
            do {
                _ = try await DayPages.visit(
                    0 ... 100,
                    firstFiledHour: { hours in filed.filter(hours.contains).min() },
                    page: { hours in
                        visited.append(hours)
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                )
                return (visited, false)
            } catch is CancellationError {
                return (visited, true)
            }
        }
        let (actual, cancelled) = try await walk.value

        #expect(actual == expected)
        #expect(cancelled)
    }
}
