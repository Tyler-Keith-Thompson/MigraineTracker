import Foundation
import PressureHistory
import TrainingSetModule

// A value read once a risk, and fed through `inout`: the job reads the history for the first kind
// that needs it and gives the same answer, or the same failure, to the rest.
/// The history's two reads for the risks of now: the year a model is fitted to, and the hours its
/// features are read from.
struct HistoryReads {
    /// The history read, the service's own.
    let history: PressureHistoryStore
    /// The time the risks are worked out for.
    let now: Date
    private var trainingEntries: Result<[PressureHistoryEntry], any Error>?
    private var features: Result<TrainingExample.Features?, any Error>?

    /// The reads of `history` for the risks at `now`; nothing is read until asked for.
    init(history: PressureHistoryStore, now: Date) {
        self.history = history
        self.now = now
    }

    /// The history a model of `hours` is fitted to, the feature span before them included.
    mutating func training(hours: Range<Date>) async throws -> [PressureHistoryEntry] {
        if let trainingEntries { return try trainingEntries.get() }
        let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-_MigraineRiskService.featureSpan), end: hours.upperBound)
        let read: Result<[PressureHistoryEntry], any Error>
        do {
            read = .success(try await history.entries(in: span).execute())
        } catch {
            read = .failure(error)
        }
        trainingEntries = read
        return try read.get()
    }

    /// The features of the newest whole hour in the three hours up to now with a weather reading, or
    /// `nil` when none has one.
    mutating func recentFeatures() async throws -> TrainingExample.Features? {
        if let features { return try features.get() }
        let read: Result<TrainingExample.Features?, any Error>
        do {
            let span = DateInterval(start: now.addingTimeInterval(-_MigraineRiskService.featureSpan), end: now)
            let recent = try await history.entries(in: span).execute()
            let hours = now.addingTimeInterval(-_MigraineRiskService.freshness) ..< now.addingTimeInterval(1)
            read = .success(try TrainingSet(entries: recent, migraineStarts: [], hours: hours).examples.last?.features)
        } catch {
            read = .failure(error)
        }
        features = read
        return try read.get()
    }
}
