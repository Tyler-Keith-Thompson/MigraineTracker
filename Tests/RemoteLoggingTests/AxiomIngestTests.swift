import Foundation
@testable import RemoteLogging
import Testing
import URLMacro

@Suite struct AxiomIngestTests {
    @Test func theEndpointIsTheDatasetsIngestOnAxiomsAPIHost() throws {
        let expected = #URL("https://api.axiom.co/v1/datasets/headfront/ingest")

        let actual = try AxiomIngest(token: "xaat-0123", dataset: "headfront").endpoint

        #expect(actual == expected)
    }

    @Test func whitespaceAroundTheTokenIsTrimmedOff() throws {
        let expected = "xaat-0123"

        let actual = try AxiomIngest(token: "  xaat-0123\n", dataset: "headfront").token

        #expect(actual == expected)
    }

    @Test(arguments: [nil, "", "   ", "\n"] as [String?])
    func noTokenOrABlankOneThrowsNoToken(token: String?) {
        let expected = AxiomIngestSetupError.noToken

        #expect(throws: expected) { try AxiomIngest(token: token, dataset: "headfront") }
    }

    @Test(arguments: ["xaat 0123", "xaat\u{1}", "xaat=0123"])
    func aTokenABearerAuthorizationCantCarryThrowsMalformedToken(token: String) {
        let expected = AxiomIngestSetupError.malformedToken

        #expect(throws: expected) { try AxiomIngest(token: token, dataset: "headfront") }
    }

    @Test(arguments: ["", "head/front", "head front", "../datasets", "héadfront", String(repeating: "a", count: 129)])
    func aDatasetNameAxiomDoesntTakeThrowsInvalidDataset(dataset: String) {
        let expected = AxiomIngestSetupError.invalidDataset

        #expect(throws: expected) { try AxiomIngest(token: "xaat-0123", dataset: dataset) }
    }

    @Test(arguments: ["a", "Headfront_logs-2", String(repeating: "a", count: 128)])
    func aDatasetNameOfLettersDigitsHyphensAndUnderscoresIsTaken(dataset: String) throws {
        let expected = "/v1/datasets/\(dataset)/ingest"

        let actual = try AxiomIngest(token: "xaat-0123", dataset: dataset).endpoint.path()

        #expect(actual == expected)
    }
}
