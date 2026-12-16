import Afluent
import BarometerService
import DependencyInjection
import Foundation
import PressureHistory
import SwiftData
import Synchronization
import Testing

// A compaction cancelled part way, at the store's own API, with no hook in it: the store saves
// each day of hours as it finishes it, and SwiftData posts `ModelContext.didSave` from inside that
// save, on the task that saved. The test cancels the task awaiting the compaction from there, so
// the cancellation lands after the first day is saved and before the next is read. Other tests'
// saves post the same notification in the same process, so the observer acts only on a save made
// under this test's run, which a task-local marks.
@Suite(.timeLimit(.minutes(1)))
struct CompactionCancellationTests {
    @Test func aCompactionCancelledDuringItsFirstDayKeepsThatDayAndLeavesTheRestAsTheyWere() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            // Three days two days apart, each with two of the barometer's readings a minute apart,
            // all long enough ago to be summed up: three pages, each with a save.
            let dayStarts = [1_699_999_200.0, 1_700_172_000, 1_700_344_800]
            let readings = dayStarts.flatMap { start in
                [0.0, 60].map { offset in
                    PressureReading(
                        pressure: Measurement(value: 100 + offset / 60, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: start + offset),
                        source: .barometer
                    )
                }
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                PressureHistoryEntry.hourly(HourlyPressure(
                    start: Date(timeIntervalSince1970: 1_699_999_200),
                    mean: Measurement(value: 100.5, unit: .kilopascals),
                    minimum: Measurement(value: 100, unit: .kilopascals),
                    maximum: Measurement(value: 101, unit: .kilopascals),
                    count: 2,
                    source: .barometer,
                    location: nil
                ))
            ] + readings.dropFirst(2).map(PressureHistoryEntry.reading)
            let run = UUID()
            let compacting = Mutex<Task<PressureHistoryCompaction, any Error>?>(nil)
            let start = SingleValueSubject<Void>()
            let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { _ in
                guard CompactionRun.id == run else { return }
                compacting.withLock { $0?.cancel() }
            }
            defer { NotificationCenter.default.removeObserver(observer) }
            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let task = CompactionRun.$id.withValue(run) {
                Task {
                    try await start.execute()
                    return try await sut.compact(now: now).execute()
                }
            }
            compacting.withLock { $0 = task }

            try start.send()
            let result = await task.result

            let actualCancelled = if case .failure(let error) = result { error is CancellationError } else { false }
            let actual = try await sut.entries(in: interval).execute()
            #expect(actualCancelled)
            #expect(actual == expected)
        }
    }
}

/// Marks the task a test's compaction runs in, so the test's observer of saves knows its own.
private enum CompactionRun {
    @TaskLocal static var id: UUID?
}
