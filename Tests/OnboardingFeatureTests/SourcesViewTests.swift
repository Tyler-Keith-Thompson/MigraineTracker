import ConcurrencyExtras
import SwiftUI
import Testing
import ViewInspector
@testable import OnboardingFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SourcesViewTests {
    @Test func everyStudyShowsItsReferenceAndALinkThatOpensIt() async throws {
        try await withMainSerialExecutor {
            let expectedReferences = Citation.all.map(\.reference)
            let expectedLinks = Citation.all.map(\.link)
            let expectedTexts = Citation.all.map { "Open \($0.shortName)" }
            var actualLinks = [URL]()
            var actualTexts = [String]()

            let sut = SourcesView {}
            try await ViewHosting.host(sut) {
                try await sut.inspection.inspect { view in
                    _ = try view.find(text: "Sources")
                    for reference in expectedReferences {
                        _ = try view.find(text: reference)
                    }
                    for link in view.findAll(ViewType.Link.self) {
                        actualLinks.append(try link.url())
                        actualTexts.append(try link.labelView().text().string())
                    }
                }
            }

            #expect(actualLinks == expectedLinks)
            #expect(actualTexts == expectedTexts)
        }
    }

    @Test func backCallsItsClosureOnce() async throws {
        try await withMainSerialExecutor {
            let expected = 1
            var backs = 0

            let sut = SourcesView { backs += 1 }
            try await ViewHosting.host(sut) {
                try await sut.inspection.inspect { view in
                    try view.find(button: "Back").tap()
                }
            }

            #expect(backs == expected)
        }
    }
}
