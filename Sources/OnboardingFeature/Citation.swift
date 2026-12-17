import Foundation
import URLMacro

/// A peer-reviewed study a figure in the onboarding comes from.
public struct Citation: Sendable, Hashable, Identifiable {
    /// The first author and year, as the pages cite it: "Kelman 2007".
    public let shortName: String
    /// The full reference: authors, title, journal, year, volume and pages.
    public let reference: String
    /// The study's DOI link.
    public let link: URL

    public var id: String { shortName }
}

extension Citation {
    // Every figure the onboarding shows comes from one of these. A new figure gets its study here
    // first, and its short name in the page's text.
    /// Every study the onboarding cites, in the order the pages cite them.
    public static let all: [Citation] = [
        Citation(
            shortName: "Kelman 2007",
            reference: """
                Kelman L. The triggers or precipitants of the acute migraine attack. \
                Cephalalgia 2007;27(5):394-402.
                """,
            link: #URL("https://doi.org/10.1111/j.1468-2982.2007.01303.x")
        ),
        Citation(
            shortName: "Prince 2004",
            reference: """
                Prince PB, Rapoport AM, Sheftell FD, Tepper SJ, Bigal ME. The effect of weather on \
                headache. Headache 2004;44(6):596-602.
                """,
            link: #URL("https://doi.org/10.1111/j.1526-4610.2004.446008.x")
        ),
        Citation(
            shortName: "Kimoto 2011",
            reference: """
                Kimoto K, Aiba S, Takashima R, et al. Influence of barometric pressure in patients with \
                migraine headache. Intern Med 2011;50(18):1923-8.
                """,
            link: #URL("https://doi.org/10.2169/internalmedicine.50.5640")
        ),
        Citation(
            shortName: "Okuma 2015",
            reference: """
                Okuma H, Okuma Y, Kitagawa Y. Examination of fluctuations in atmospheric pressure \
                related to migraine. SpringerPlus 2015;4:790.
                """,
            link: #URL("https://doi.org/10.1186/s40064-015-1592-4")
        ),
        Citation(
            shortName: "Zebenholzer 2011",
            reference: """
                Zebenholzer K, Rudel E, Frantal S, et al. Migraine and weather: a prospective \
                diary-based analysis. Cephalalgia 2011;31(4):391-400.
                """,
            link: #URL("https://doi.org/10.1177/0333102410385580")
        ),
        Citation(
            shortName: "Li 2025",
            reference: """
                Li S, Liu Q, Ma M, Fang J, He L. Association between weather conditions and migraine: \
                a systematic review and meta-analysis. J Neurol 2025;272(5):346.
                """,
            link: #URL("https://doi.org/10.1007/s00415-025-13078-0")
        )
    ]
}
