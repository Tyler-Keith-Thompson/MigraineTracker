import Foundation
import Testing
@testable import OnboardingFeature

// Every figure the onboarding shows names its study, by first author and year, and every study is
// in the sources screen's list with a DOI link.
@Suite
struct CitationTests {
    @Test func everyParagraphWithAFigureCitesAStudyInTheSources() {
        let paragraphs = [InformationPage.weather, .pressure, .headfront].flatMap(\.paragraphs)
            + [
                PermissionPage.motion(deviceName: "iPhone"),
                .location(deviceName: "iPhone", hasBarometer: true),
                .location(deviceName: "iPad", hasBarometer: false)
            ].flatMap(\.paragraphs)
        let shortNames = Citation.all.map(\.shortName)

        let actual = paragraphs.filter { paragraph in
            paragraph.contains(where: \.isNumber) && !shortNames.contains { paragraph.contains($0) }
        }

        #expect(actual.isEmpty)
    }

    // A name and year cited on a page but missing from the list, a typo such as "Kimoto 2012"
    // included, would leave a figure with no source to open.
    @Test func everyStudyCitedOnAPageIsInTheSources() throws {
        let paragraphs = [InformationPage.weather, .pressure, .headfront].flatMap(\.paragraphs)
        let shortNames = Set(Citation.all.map(\.shortName))
        let cited = try Regex(#"[A-Z][a-z]+ (19|20)\d\d"#)
        let expected = [String]()

        let actual = paragraphs
            .flatMap { paragraph in paragraph.matches(of: cited).map { String(paragraph[$0.range]) } }
            .filter { !shortNames.contains($0) }

        #expect(actual == expected)
    }

    @Test func everyStudyInTheSourcesIsCitedOnAPage() {
        let paragraphs = [InformationPage.weather, .pressure, .headfront].flatMap(\.paragraphs)
        let expected = [String]()

        let actual = Citation.all.map(\.shortName).filter { name in !paragraphs.contains { $0.contains(name) } }

        #expect(actual == expected)
    }

    @Test func everyStudyLinksToItsDOI() {
        let expected = [
            "https://doi.org/10.1111/j.1468-2982.2007.01303.x",
            "https://doi.org/10.1111/j.1526-4610.2004.446008.x",
            "https://doi.org/10.2169/internalmedicine.50.5640",
            "https://doi.org/10.1186/s40064-015-1592-4",
            "https://doi.org/10.1177/0333102410385580",
            "https://doi.org/10.1007/s00415-025-13078-0"
        ]

        let actual = Citation.all.map(\.link.absoluteString)

        #expect(actual == expected)
    }

    @Test func everyStudyHasItsOwnShortName() {
        let expected = Citation.all.count

        let actual = Set(Citation.all.map(\.id)).count

        #expect(actual == expected)
    }
}
