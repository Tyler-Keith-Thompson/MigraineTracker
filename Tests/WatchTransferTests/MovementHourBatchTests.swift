import Foundation
import Testing
import WatchMovement
import WatchTransfer

@Suite
struct MovementHourBatchTests {
    @Test func aBatchArrivesAsItWasSentToTheBit() throws {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = MovementHourBatch(hours: [
            MovementHour(start: start, recordedSeconds: 3_600, meanMovement: 24.123456789, stillMinutes: 12, isWorn: true),
            MovementHour(start: start.addingTimeInterval(3_600), recordedSeconds: 1, meanMovement: 0, stillMinutes: 60, isWorn: false)
        ])

        let actual = try MovementHourBatch(userInfo: expected.userInfo)

        #expect(actual == expected)
    }

    // An hour as it travels: 40 bytes, five numbers of 8, most significant byte first. 1,797,379,200 is
    // 0x41DAC87AE0000000 as a Double's bits, 3,600 0x40AC2000…, 24.5 0x40388000…, 12 0x4028… and 1 0x3FF0….
    @Test func anHourTravelsAsFiveNumbersUnderTheMovementsOwnKey() {
        let hour = MovementHour(
            start: Date(timeIntervalSince1970: 1_797_379_200),
            recordedSeconds: 3_600,
            meanMovement: 24.5,
            stillMinutes: 12,
            isWorn: true
        )
        let expected = ["movementHours": [1_797_379_200, 3_600, 24.5, 12, 1].reduce(into: Data()) { (bytes: inout Data, number: Double) in
            withUnsafeBytes(of: number.bitPattern.bigEndian) { bytes.append(contentsOf: $0) }
        }]

        let actual = MovementHourBatch(hours: [hour]).userInfo

        #expect(actual == expected)
        #expect(actual["movementHours"]?.count == 40)
    }

    @Test func onlyUserInfoWithTheMovementsKeyIsMeantAsABatch() {
        #expect(MovementHourBatch.isBatch(["movementHours": Data()]))
        #expect(!MovementHourBatch.isBatch(["barometerReadings": Data()]))
        #expect(!PressureReadingBatch.isBatch(MovementHourBatch(hours: []).userInfo))
    }

    // No key; a byte short; and, one figure at a time, what no hour can hold: a start past the whole
    // hour, seconds of 0, past 3,600 and not whole, a movement below 0 and not finite, still minutes below
    // 0, past 60 and not whole, and a worn mark that is neither.
    @Test func userInfoThatHoldsNoHourIsMalformed() {
        func userInfo(_ numbers: [Double]) -> [String: Data] {
            ["movementHours": numbers.reduce(into: Data()) { bytes, number in
                withUnsafeBytes(of: number.bitPattern.bigEndian) { bytes.append(contentsOf: $0) }
            }]
        }
        let whole = userInfo([1_797_379_200, 3_600, 24.5, 12, 1])
        let malformed: [[String: Data]] = [
            [:],
            ["movementHours": (whole["movementHours"] ?? Data()).dropLast()],
            userInfo([1_797_379_201, 3_600, 24.5, 12, 1]),
            userInfo([.infinity, 3_600, 24.5, 12, 1]),
            userInfo([1_797_379_200, 0, 24.5, 12, 1]),
            userInfo([1_797_379_200, 3_601, 24.5, 12, 1]),
            userInfo([1_797_379_200, 1.5, 24.5, 12, 1]),
            userInfo([1_797_379_200, 3_600, -0.5, 12, 1]),
            userInfo([1_797_379_200, 3_600, .nan, 12, 1]),
            userInfo([1_797_379_200, 3_600, 24.5, -1, 1]),
            userInfo([1_797_379_200, 3_600, 24.5, 61, 1]),
            userInfo([1_797_379_200, 3_600, 24.5, 1.5, 1]),
            userInfo([1_797_379_200, 3_600, 24.5, 12, 2])
        ]

        #expect(throws: Never.self) { try MovementHourBatch(userInfo: whole) }
        for userInfo in malformed {
            #expect(throws: MalformedUserInfo.self) { try MovementHourBatch(userInfo: userInfo) }
        }
    }
}
