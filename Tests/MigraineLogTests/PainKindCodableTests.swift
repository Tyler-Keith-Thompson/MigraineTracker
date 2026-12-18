import Foundation
import MigraineLog
import Testing

// The form the preference keeps and the watch and the iPhone send: the kind by name, with where the
// joint pain is or the name the person gave it.
struct PainKindCodableTests {
    @Test(arguments: [
        PainKind.migraine,
        .headache,
        .jointPain(nil),
        .jointPain(.hands),
        .jointPain(.other),
        .backPain,
        .other(name: try PainName("Sinus pain"))
    ])
    func everyKindDecodesAsItWasEncoded(kind: PainKind) throws {
        let expected = kind

        let actual = try JSONDecoder().decode(PainKind.self, from: try JSONEncoder().encode(kind))

        #expect(actual == expected)
    }

    @Test(arguments: [
        (PainKind.migraine, #"{"kind":"migraine"}"#),
        (.headache, #"{"kind":"headache"}"#),
        (.jointPain(nil), #"{"kind":"jointPain"}"#),
        (.jointPain(.knees), #"{"kind":"jointPain","where":"knees"}"#),
        (.backPain, #"{"kind":"backPain"}"#),
        (.other(name: try PainName("Jaw")), #"{"kind":"other","name":"Jaw"}"#)
    ])
    func eachKindIsWrittenByName(kind: PainKind, json: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let expected = json

        let actual = String(bytes: try encoder.encode(kind), encoding: .utf8)

        #expect(actual == expected)
    }

    @Test(arguments: [
        #"{"kind":"toothache"}"#,
        #"{"kind":"jointPain","where":"elbows"}"#,
        #"{"kind":"other"}"#,
        #"{"kind":"other","name":"  "}"#,
        #"{"where":"knees"}"#,
        #"{"kind":3}"#
    ])
    func whatNamesNoKindThisVersionKnowsThrows(json: String) {
        let data = Data(json.utf8)

        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PainKind.self, from: data) }
    }

    @Test func aNameIsTrimmedWhenDecoded() throws {
        let data = Data(#"{"kind":"other","name":" Jaw "}"#.utf8)
        let expected = PainKind.other(name: try PainName("Jaw"))

        let actual = try JSONDecoder().decode(PainKind.self, from: data)

        #expect(actual == expected)
    }

    // A later version may write keys this one doesn't know beside the ones it does.
    @Test func keysThisVersionDoesNotKnowAreIgnored() throws {
        let data = Data(#"{"kind":"headache","side":"left"}"#.utf8)
        let expected = PainKind.headache

        let actual = try JSONDecoder().decode(PainKind.self, from: data)

        #expect(actual == expected)
    }
}
