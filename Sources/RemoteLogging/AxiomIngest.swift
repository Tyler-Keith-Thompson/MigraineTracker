import Foundation
import RESTServiceURLSession
import URLMacro

/// An Axiom dataset's ingest endpoint and the API token that may write to it.
package struct AxiomIngest: Sendable, Equatable {
    /// Where the dataset's entries are posted: `https://api.axiom.co/v1/datasets/{dataset}/ingest`.
    package let endpoint: URL
    /// The API token, trimmed of whitespace; never logged.
    package let token: String

    /// The ingest of `dataset` with `token`.
    ///
    /// - Parameters:
    ///   - token: The Axiom API token; whitespace and newlines around it are trimmed off.
    ///   - dataset: The dataset's name.
    /// - Throws: ``AxiomIngestSetupError/noToken`` for a `nil` or blank token,
    ///   ``AxiomIngestSetupError/malformedToken`` for one a bearer authorization can't carry, and
    ///   ``AxiomIngestSetupError/invalidDataset`` for a dataset name that isn't 1 to 128 ASCII
    ///   letters, digits, hyphens and underscores.
    package init(token: String?, dataset: String) throws(AxiomIngestSetupError) {
        let token = (token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw .noToken
        }
        guard (try? Credentials.bearer(token)) != nil else {
            throw .malformedToken
        }
        guard dataset.isDatasetName else {
            throw .invalidDataset
        }
        self.token = token
        endpoint = Self.datasets.appending(path: dataset).appending(path: "ingest")
    }

    /// Axiom's datasets, under its US region's API host.
    private static let datasets = #URL("https://api.axiom.co/v1/datasets")
}

/// Why an Axiom ingest couldn't be made.
package enum AxiomIngestSetupError: Error, Equatable {
    /// No token, or a blank one: the build carries none.
    case noToken
    /// A token a bearer authorization can't carry.
    case malformedToken
    /// A dataset name Axiom doesn't take, or one that would change the endpoint's path.
    case invalidDataset
}

extension String {
    // Axiom's own rule for a dataset's name, which also keeps it one path segment.
    /// Whether the string is 1 to 128 ASCII letters, digits, hyphens and underscores.
    fileprivate var isDatasetName: Bool {
        (1...128).contains(utf8.count)
            && unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_") }
    }
}
