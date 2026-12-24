import Telemetry
import Testing

@Suite
struct TelemetryAttributeTests {
    // The pinned list: a key added here is a key every span and metric may carry, so adding one is a
    // decision about what leaves the device, made in this test too.
    @Test func theAttributeKeysAreTheStageTheOutcomeTheErrorsCaseAndWhatIsSaidOfTheAppAndTheDevice() {
        let expected = ["stage", "outcome", "error.case", "app.version", "os.version", "device.family"]

        let actual = TelemetryAttribute.allCases.map(\.rawValue)

        #expect(actual == expected)
    }

    @Test func aStageEndsInSuccessFailureOrCancellation() {
        let expected = ["success", "failure", "cancelled"]

        let actual = StageOutcome.allCases.map(\.rawValue)

        #expect(actual == expected)
    }

    @Test func aStagesMetricsAreItsDurationAndItsFailures() {
        let expected = ["stage.duration", "stage.failures"]

        let actual = [StageMetric.duration, StageMetric.failures]

        #expect(actual == expected)
    }
}
