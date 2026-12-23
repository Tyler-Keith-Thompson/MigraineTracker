import DesignSystem
import SwiftUI
import URLMacro

/// The settings screen's credit for the data the app reads: the weather from Open-Meteo, and the
/// air quality from the CAMS European air quality forecasts' ENSEMBLE data through Open-Meteo, both
/// under Creative Commons Attribution 4.0, each with a link to its page.
struct DataSourcesSection: View {
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @ScaledSpacing(.withinItem) private var linkSpacing
    @ScaledMetric(relativeTo: .footnote) private var linkHeight: CGFloat = 44

    // A footnote's size, as a credit is, under the screen's last heading; each link in front and
    // underlined, and at least 44 points tall, so a small line is still easy to hit.
    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading("Data sources")
            ForEach(DataSource.allCases, id: \.self) { source in
                VStack(alignment: .leading, spacing: linkSpacing) {
                    InlineNote(source.credit)
                        .leadingReadableWidth()
                    Link(destination: source.link) {
                        Text(source.linkTitle)
                            .font(.footnoteRegular.weight(.semibold))
                            .underline()
                            .foregroundStyle(Color.front)
                            // A link centres text that wraps; the section reads down its leading edge.
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: linkHeight, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(source.linkTitle)
                    .accessibilityIdentifier(source.identifier)
                }
            }
        }
    }
}

extension DataSourcesSection {
    /// A source of the app's data, or the licence they share, and its credit.
    enum DataSource: CaseIterable {
        case weather
        case airQuality
        case licence

        /// What the section says of it.
        var credit: String {
            switch self {
            case .weather: "Weather data by Open-Meteo.com."
            case .airQuality: "Air quality data from the CAMS European air quality forecasts, ENSEMBLE data, by Open-Meteo.com."
            case .licence: "Both are shared under the Creative Commons Attribution 4.0 licence."
            }
        }

        /// What its link says, which VoiceOver reads too.
        var linkTitle: String {
            switch self {
            case .weather: "Visit Open-Meteo.com"
            case .airQuality: "Open the air quality data's page"
            case .licence: "Open the licence"
            }
        }

        /// The page its link opens.
        var link: URL {
            switch self {
            case .weather: #URL("https://open-meteo.com/")
            case .airQuality: #URL("https://open-meteo.com/en/docs/air-quality-api")
            case .licence: #URL("https://creativecommons.org/licenses/by/4.0/")
            }
        }

        /// The link's accessibility identifier, which tests find it by.
        var identifier: String {
            switch self {
            case .weather: "weatherDataSource"
            case .airQuality: "airQualityDataSource"
            case .licence: "dataLicence"
            }
        }
    }
}
