import PressureTrend

extension HomeView {
    /// What the screen shows: a case for each state it can be in.
    enum ViewState: Equatable {
        case waiting
        case reading(ShownPressure, PressureTendency)
        case unavailable
        case notAuthorized

        /// The state `update` puts the screen in.
        init(_ update: LiveReadings.Update) {
            switch update {
            case .reading(let shown, let tendency): self = .reading(shown, tendency)
            case .ended(.unavailable): self = .unavailable
            case .ended(.notAuthorized): self = .notAuthorized
            }
        }
    }
}
