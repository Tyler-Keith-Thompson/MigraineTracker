@testable import TelemetryExport
import Testing

@Suite
struct AxiomOTLPTests {
    @Test func aTokenIsTrimmedAndBothDatasetsKept() throws {
        let actual = try AxiomOTLP(token: "  xaat-0123\n", tracesDataset: "headfront-traces", metricsDataset: "headfront_metrics")

        #expect(actual.token == "xaat-0123")
        #expect(actual.tracesDataset == "headfront-traces")
        #expect(actual.metricsDataset == "headfront_metrics")
    }

    @Test(arguments: [String?.none, "", "  \n\t"])
    func noTokenOrABlankOneThrowsNoToken(token: String?) {
        #expect(throws: AxiomOTLPSetupError.noToken) {
            try AxiomOTLP(token: token, tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
        }
    }

    @Test(arguments: ["xaat 0123", "xaat-0123\u{7F}", "xaat-é"])
    func aTokenABearerCantCarryThrowsMalformedToken(token: String) {
        #expect(throws: AxiomOTLPSetupError.malformedToken) {
            try AxiomOTLP(token: token, tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
        }
    }

    @Test(arguments: [
        ("", "headfront-metrics"),
        ("headfront-traces", ""),
        ("headfront traces", "headfront-metrics"),
        ("headfront-traces", "headfront/metrics"),
        ("headfront-tracés", "headfront-metrics"),
        (String(repeating: "a", count: 129), "headfront-metrics")
    ])
    func aDatasetAxiomDoesntTakeThrowsInvalidDataset(traces: String, metrics: String) {
        #expect(throws: AxiomOTLPSetupError.invalidDataset) {
            try AxiomOTLP(token: "xaat-0123", tracesDataset: traces, metricsDataset: metrics)
        }
    }

    @Test func aDatasetOfOneOrOfAHundredAndTwentyEightCharactersIsTaken() throws {
        let longest = String(repeating: "a", count: 128)

        let actual = try AxiomOTLP(token: "xaat-0123", tracesDataset: "a", metricsDataset: longest)

        #expect(actual.tracesDataset == "a")
        #expect(actual.metricsDataset == longest)
    }

    @Test func theEndpointsAreAxiomsOTLPTracesAndMetrics() {
        let expected = ["https://api.axiom.co/v1/traces", "https://api.axiom.co/v1/metrics"]

        let actual = [AxiomOTLP.tracesEndpoint.absoluteString, AxiomOTLP.metricsEndpoint.absoluteString]

        #expect(actual == expected)
    }
}
