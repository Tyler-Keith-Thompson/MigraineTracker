extension RiskQuestionAnswer {
    /// The device a person answered a question on, which decides what they are told to do when a Yes
    /// can't be saved.
    package enum Device: Hashable, Sendable {
        /// The iPhone or iPad, whose app holds the whole log.
        case iPhone
        /// The Apple Watch, which only holds what the iPhone hasn't confirmed yet.
        case watch
    }
}
