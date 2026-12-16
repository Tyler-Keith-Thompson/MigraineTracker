/// What a weather fill did.
public enum WeatherFillResult: Sendable, Hashable {
    /// It stored `hours` readings, one for each hour the history lacked; none when it lacked none.
    case filled(hours: Int)
    /// It stored nothing: no location is known yet to ask the weather source about.
    case noLocation
}
