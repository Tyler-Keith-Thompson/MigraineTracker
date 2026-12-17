import Foundation
import MigraineLog
import Testing
import WatchTransfer

// What a migraine's user info holds, worked out by hand: the identifier's 16 bytes, each date as the
// bits of its seconds since 2001, most significant byte first, and the severity's name in UTF-8.
@Suite
struct MigraineEntryUserInfoTests {
    @Test func aMigraineWithNoEndOrSeverityCarriesItsIdentifierAndStartAlone() {
        let entry = MigraineEntry(
            id: UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)),
            start: Date(timeIntervalSinceReferenceDate: 1)
        )
        let expected: [String: Data] = [
            "id": Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
            "start": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
        ]

        let actual = entry.userInfo

        #expect(actual == expected)
    }

    @Test func aMigraineWithAnEndAndASeverityCarriesThemToo() {
        let entry = MigraineEntry(
            id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255)),
            start: Date(timeIntervalSinceReferenceDate: -2),
            end: Date(timeIntervalSinceReferenceDate: 0.5),
            severity: .moderate
        )
        let expected: [String: Data] = [
            "id": Data([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255]),
            "start": Data([0xC0, 0, 0, 0, 0, 0, 0, 0]),
            "end": Data([0x3F, 0xE0, 0, 0, 0, 0, 0, 0]),
            "severity": Data("moderate".utf8)
        ]

        let actual = entry.userInfo

        #expect(actual == expected)
    }

    @Test func userInfoLaidOutByHandReadsBackAsItsMigraine() throws {
        let userInfo: [String: Data] = [
            "id": Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
            "start": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "end": Data([0x40, 0, 0, 0, 0, 0, 0, 0]),
            "severity": Data("severe".utf8)
        ]
        let expected = MigraineEntry(
            id: UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)),
            start: Date(timeIntervalSinceReferenceDate: 1),
            end: Date(timeIntervalSinceReferenceDate: 2),
            severity: .severe
        )

        let actual = try MigraineEntry(userInfo: userInfo)

        #expect(actual == expected)
    }

    @Test(arguments: [MigraineEntry.Severity.mild, .moderate, .severe])
    func everySeverityTravelsUnchanged(_ severity: MigraineEntry.Severity) throws {
        let expected = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000.25), end: nil, severity: severity)

        let actual = try MigraineEntry(userInfo: expected.userInfo)

        #expect(actual == expected)
    }

    @Test func aSeverityThisVersionDoesNotKnowReadsAsNone() throws {
        let sent = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000))
        var userInfo = sent.userInfo
        userInfo["severity"] = Data("excruciating".utf8)
        let expected = sent

        let actual = try MigraineEntry(userInfo: userInfo)

        #expect(actual == expected)
    }

    @Test func keysThisVersionDoesNotKnowAreIgnored() throws {
        let sent = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000))
        var userInfo = sent.userInfo
        userInfo["note"] = Data("later".utf8)
        let expected = sent

        let actual = try MigraineEntry(userInfo: userInfo)

        #expect(actual == expected)
    }

    @Test func emptyUserInfoThrowsMalformedUserInfo() {
        let userInfo: [String: Data] = [:]

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    @Test func userInfoWithoutAnIdentifierThrowsMalformedUserInfo() {
        var userInfo = MigraineEntry(start: Date(timeIntervalSince1970: 1)).userInfo
        userInfo["id"] = nil

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    @Test func userInfoWithoutAStartThrowsMalformedUserInfo() {
        var userInfo = MigraineEntry(start: Date(timeIntervalSince1970: 1)).userInfo
        userInfo["start"] = nil

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    @Test(arguments: [15, 17])
    func anIdentifierOfOtherThanSixteenBytesThrowsMalformedUserInfo(_ count: Int) {
        var userInfo = MigraineEntry(start: Date(timeIntervalSince1970: 1)).userInfo
        userInfo["id"] = Data(repeating: 1, count: count)

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    @Test(arguments: ["start", "end"], [7, 9])
    func aTimeOfOtherThanEightBytesThrowsMalformedUserInfo(_ key: String, _ count: Int) {
        var userInfo = MigraineEntry(start: Date(timeIntervalSince1970: 1)).userInfo
        userInfo[key] = Data(repeating: 0, count: count)

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    // Infinity's bits, negative infinity's and a NaN's.
    @Test(arguments: ["start", "end"], [
        Data([0x7F, 0xF0, 0, 0, 0, 0, 0, 0]),
        Data([0xFF, 0xF0, 0, 0, 0, 0, 0, 0]),
        Data([0x7F, 0xF8, 0, 0, 0, 0, 0, 0])
    ])
    func aTimeThatIsNotFiniteThrowsMalformedUserInfo(_ key: String, _ bytes: Data) {
        var userInfo = MigraineEntry(start: Date(timeIntervalSince1970: 1)).userInfo
        userInfo[key] = bytes

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    @Test func theLargestFiniteTimeIsKept() throws {
        let expected = MigraineEntry(id: UUID(), start: Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude))

        let actual = try MigraineEntry(userInfo: expected.userInfo)

        #expect(actual == expected)
    }
}
