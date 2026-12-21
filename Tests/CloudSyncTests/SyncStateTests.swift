import CloudSync
import Foundation
import Testing

// The sync's state as the pass writes it to its store, a binary property list, and reads it back.
@Suite
struct SyncStateTests {
    @Test func theStateReadsBackWithTheSystemFieldsOfEachEntry() throws {
        var state = SyncState()
        state.enabled = false
        state.account = "person"
        state.engineState = Data("engine".utf8)
        state.inbox = [CloudRecord(name: "a", layout: 1, keyIdentifier: Data([1]), payload: Data([2]))]
        state.systemFields = ["b": Data([9]), "c": Data([8])]
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let expected = state

        let actual = try PropertyListDecoder().decode(SyncState.self, from: try encoder.encode(state))

        #expect(actual == expected)
    }

    // A state written before the system fields were kept, or before the inbox was, reads as it was,
    // with none of them, rather than failing and starting the sync again from the account.
    @Test func aStateWrittenBeforeAFieldExistedReadsWithThatFieldEmpty() throws {
        struct EarlierState: Encodable {
            var enabled: Bool
            var account: String?
            var engineState: Data?
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(EarlierState(enabled: true, account: "person", engineState: Data("engine".utf8)))
        var expected = SyncState()
        expected.account = "person"
        expected.engineState = Data("engine".utf8)

        let actual = try PropertyListDecoder().decode(SyncState.self, from: data)

        #expect(actual == expected)
        #expect(actual.inbox.isEmpty)
        #expect(actual.systemFields.isEmpty)
    }

    @Test func aFieldPresentThatDoesNotReadThrows() throws {
        struct DamagedState: Encodable {
            var enabled: Bool
            var systemFields: String
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(DamagedState(enabled: true, systemFields: "not fields"))

        #expect(throws: DecodingError.self) { try PropertyListDecoder().decode(SyncState.self, from: data) }
    }
}
