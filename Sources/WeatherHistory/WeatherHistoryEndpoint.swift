import Foundation
import URLMacro

// Open-Meteo's forecast API holds the last three months or so and its archive everything older, so
// a request goes to one or the other by how old its hours are (BackfillPlan decides). Both take the
// same parameters and answer in the same shape.
/// Which of the weather source's APIs a request goes to.
public enum WeatherHistoryEndpoint: Sendable, Hashable, CaseIterable {
    /// Open-Meteo's forecast API, which holds about the last 92 days as well as the days ahead.
    case forecast
    /// Open-Meteo's historical weather API, which holds every day from 1940 on.
    case archive

    /// The URL requests to this API go to, before their query.
    var url: URL {
        switch self {
        case .forecast: #URL("https://api.open-meteo.com/v1/forecast")
        case .archive: #URL("https://archive-api.open-meteo.com/v1/archive")
        }
    }
}
