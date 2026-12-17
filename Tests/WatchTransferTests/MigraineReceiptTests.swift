import Foundation
import MigraineLog
import Testing
import WatchTransfer

// What a receipt's user info holds, worked out by hand: the migraine's identifier's 16 bytes under
// "received", and nothing else.
@Suite
struct MigraineReceiptTests {
    @Test func aReceiptCarriesTheMigrainesIdentifierUnderReceived() {
        let receipt = MigraineReceipt(id: UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)))
        let expected: [String: Data] = ["received": Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])]

        let actual = receipt.userInfo

        #expect(actual == expected)
    }

    @Test func userInfoLaidOutByHandReadsBackAsItsReceipt() throws {
        let userInfo: [String: Data] = [
            "received": Data([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255]),
            "later": Data([7])
        ]
        let expected = MigraineReceipt(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255)))

        let actual = try MigraineReceipt(userInfo: userInfo)

        #expect(actual == expected)
    }

    @Test func aMigrainesUserInfoIsNoReceipt() {
        let userInfo: [String: Data] = [
            "id": Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
            "start": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
        ]

        #expect(throws: MalformedUserInfo.self) {
            try MigraineReceipt(userInfo: userInfo)
        }
    }

    @Test func aReceiptIsNoMigraine() {
        let userInfo: [String: Data] = ["received": Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])]

        #expect(throws: MalformedUserInfo.self) {
            try MigraineEntry(userInfo: userInfo)
        }
    }

    @Test(arguments: [0, 1, 15, 17])
    func anIdentifierOfOtherThanSixteenBytesThrowsMalformedUserInfo(_ count: Int) {
        let userInfo: [String: Data] = ["received": Data(repeating: 1, count: count)]

        #expect(throws: MalformedUserInfo.self) {
            try MigraineReceipt(userInfo: userInfo)
        }
    }

    @Test func emptyUserInfoThrowsMalformedUserInfo() {
        let userInfo: [String: Data] = [:]

        #expect(throws: MalformedUserInfo.self) {
            try MigraineReceipt(userInfo: userInfo)
        }
    }
}
