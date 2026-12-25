import Foundation
import WatchMovement

// As a batch of readings travels (PressureReadingBatch): every hour in one value under one key, each
// number as its Double's bits, so the hours that arrive equal those sent to the bit. Its own key,
// apart from every other kind of user info, so the iPhone tells it by it (WatchInbox).
/// Hours of the watch's movement as they travel to the iPhone.
public struct MovementHourBatch: Sendable, Hashable {
    /// The hours, in the order they were given.
    public let hours: [MovementHour]

    /// A batch of `hours`.
    ///
    /// - Parameter hours: The hours to send.
    public init(hours: [MovementHour]) {
        self.hours = hours
    }

    /// The batch `userInfo` holds, as ``userInfo`` wrote it.
    ///
    /// Keys other than the batch's are ignored.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Throws: ``MalformedUserInfo`` when `userInfo` holds no batch, or one whose length isn't a
    ///   whole number of hours, or that holds what no hour can be: a start that isn't a whole hour
    ///   of UTC, seconds outside 1 through 3,600, a movement below 0 or not finite, still minutes
    ///   outside 0 through 60, or a worn mark other than 0 or 1.
    public init(userInfo: [String: Data]) throws(MalformedUserInfo) {
        guard let data = userInfo[Self.key], data.count.isMultiple(of: Self.hourByteCount) else {
            throw MalformedUserInfo()
        }
        let bytes = Array(data)
        var hours: [MovementHour] = []
        for start in stride(from: 0, to: bytes.count, by: Self.hourByteCount) {
            let numbers = stride(from: start, to: start + Self.hourByteCount, by: 8).compactMap { Double(bigEndianBytes: bytes[$0 ..< $0 + 8]) }
            guard let hour = MovementHour(numbers) else { throw MalformedUserInfo() }
            hours.append(hour)
        }
        self.hours = hours
    }

    /// The user info that carries this batch to the iPhone.
    public var userInfo: [String: Data] {
        [Self.key: hours.reduce(into: Data()) { bytes, hour in
            hour.numbers.forEach { bytes.append($0.bigEndianBytes) }
        }]
    }

    /// Whether `userInfo` is meant to hold a batch, whether or not it holds one that reads.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Returns: `true` when it has the batch's key.
    package static func isBatch(_ userInfo: [String: Data]) -> Bool {
        userInfo[key] != nil
    }

    /// The key a batch's user info holds its hours under.
    private static let key = "movementHours"
    /// The bytes each hour takes: five numbers of 8.
    private static let hourByteCount = 40
}

extension MovementHour {
    /// The hour as it travels: its start in seconds since 1970, the seconds recorded, the movement,
    /// the still minutes, and 1 when it looks worn or 0.
    fileprivate var numbers: [Double] {
        [start.timeIntervalSince1970, Double(recordedSeconds), meanMovement, Double(stillMinutes), isWorn ? 1 : 0]
    }

    /// The hour `numbers` hold, as ``numbers`` gives them, or nil when they hold none.
    fileprivate init?(_ numbers: [Double]) {
        guard numbers.count == 5,
              let recordedSeconds = Int(exactly: numbers[1]), (1 ... 3_600).contains(recordedSeconds),
              numbers[2] >= 0,
              let stillMinutes = Int(exactly: numbers[3]), (0 ... 60).contains(stillMinutes),
              numbers[4] == 0 || numbers[4] == 1
        else { return nil }
        let start = Date(timeIntervalSince1970: numbers[0])
        guard MovementHour.start(holding: start) == start else { return nil }
        self.init(start: start, recordedSeconds: recordedSeconds, meanMovement: numbers[2], stillMinutes: stillMinutes, isWorn: numbers[4] == 1)
    }
}
