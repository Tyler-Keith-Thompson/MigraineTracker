import Foundation
import MigraineLog
import Testing

struct MigraineEntryTests {
    @Test func aNewEntryHasItsStartAndNoEndOrSeverity() {
        let start = Date(timeIntervalSince1970: 1_797_349_320)
        let expectedEnd: Date? = nil
        let expectedSeverity: MigraineEntry.Severity? = nil

        let actual = MigraineEntry(start: start)

        #expect(actual.start == start)
        #expect(actual.end == expectedEnd)
        #expect(actual.severity == expectedSeverity)
    }

    @Test func aNewEntryIsAMigraineUnlessItIsGivenAKind() {
        let start = Date(timeIntervalSince1970: 1_797_349_320)
        let expected: [PainKind] = [.migraine, .jointPain(.hands)]

        let actual = [MigraineEntry(start: start).kind, MigraineEntry(start: start, kind: .jointPain(.hands)).kind]

        #expect(actual == expected)
    }

    @Test func entriesDifferingInKindAreNotEqual() throws {
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let start = Date(timeIntervalSince1970: 10)

        let first = MigraineEntry(id: id, start: start, kind: .migraine)
        let second = MigraineEntry(id: id, start: start, kind: .headache)

        #expect(first != second)
    }

    @Test func twoEntriesMadeAtTheSameStartAreDifferentEntries() {
        let start = Date(timeIntervalSince1970: 1_797_349_320)

        let first = MigraineEntry(start: start)
        let second = MigraineEntry(start: start)

        #expect(first.id != second.id)
        #expect(first != second)
    }

    @Test func anEntryKeepsTheIdentifierItIsGiven() throws {
        let expected = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))

        let actual = MigraineEntry(id: expected, start: Date(timeIntervalSince1970: 0))

        #expect(actual.id == expected)
    }

    @Test func entriesWithTheSameFieldsAreEqual() throws {
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let start = Date(timeIntervalSince1970: 10)
        let end = Date(timeIntervalSince1970: 20)

        let first = MigraineEntry(id: id, start: start, end: end, severity: .moderate)
        let second = MigraineEntry(id: id, start: start, end: end, severity: .moderate)

        #expect(first == second)
    }

    @Test func entriesDifferingInSeverityAreNotEqual() throws {
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let start = Date(timeIntervalSince1970: 10)

        let first = MigraineEntry(id: id, start: start, end: nil, severity: .mild)
        let second = MigraineEntry(id: id, start: start, end: nil, severity: .severe)

        #expect(first != second)
    }

    @Test func thereAreThreeSeveritiesFromMildToSevere() {
        let expected: [MigraineEntry.Severity] = [.mild, .moderate, .severe]

        let actual = MigraineEntry.Severity.allCases

        #expect(actual == expected)
    }
}
