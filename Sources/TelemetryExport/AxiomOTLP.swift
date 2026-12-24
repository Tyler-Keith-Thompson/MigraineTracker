import Foundation
import RESTServiceURLSession
import URLMacro

/// Axiom's OTLP/HTTP endpoints, the datasets traces and metrics go to, and the API token that may
/// write to both.
package struct AxiomOTLP: Sendable, Equatable {
    /// Where traces are posted.
    package static let tracesEndpoint = #URL("https://api.axiom.co/v1/traces")
    /// Where metrics are posted.
    package static let metricsEndpoint = #URL("https://api.axiom.co/v1/metrics")

    /// The API token, trimmed of whitespace; never logged.
    package let token: String
    /// The dataset traces go to, of kind otel:traces:v1.
    package let tracesDataset: String
    /// The dataset metrics go to, of kind otel:metrics:v1.
    package let metricsDataset: String

    /// The endpoints with `token`, sending traces to `tracesDataset` and metrics to `metricsDataset`.
    ///
    /// - Parameters:
    ///   - token: The Axiom API token; whitespace and newlines around it are trimmed off.
    ///   - tracesDataset: The traces' dataset.
    ///   - metricsDataset: The metrics' dataset.
    /// - Throws: ``AxiomOTLPSetupError/noToken`` for a `nil` or blank token,
    ///   ``AxiomOTLPSetupError/malformedToken`` for one a bearer authorization can't carry, and
    ///   ``AxiomOTLPSetupError/invalidDataset`` for a dataset name that isn't 1 to 128 ASCII letters,
    ///   digits, hyphens and underscores.
    package init(token: String?, tracesDataset: String, metricsDataset: String) throws(AxiomOTLPSetupError) {
        let token = (token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw .noToken
        }
        guard (try? Credentials.bearer(token)) != nil else {
            throw .malformedToken
        }
        guard tracesDataset.isDatasetName, metricsDataset.isDatasetName else {
            throw .invalidDataset
        }
        self.token = token
        self.tracesDataset = tracesDataset
        self.metricsDataset = metricsDataset
    }
}

/// Why Axiom's OTLP endpoints couldn't be set up.
package enum AxiomOTLPSetupError: Error, Equatable {
    /// No token, or a blank one: the build carries none.
    case noToken
    /// A token a bearer authorization can't carry.
    case malformedToken
    /// A dataset name Axiom doesn't take, or one a header field can't carry.
    case invalidDataset
}

extension String {
    // Axiom's own rule for a dataset's name, as RemoteLogging's ingest checks it; the few lines are
    // written again rather than shared, which would make the exporter depend on log shipping.
    /// Whether the string is 1 to 128 ASCII letters, digits, hyphens and underscores.
    fileprivate var isDatasetName: Bool {
        (1...128).contains(utf8.count)
            && unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_") }
    }
}
