/// What a weather fill did.
public enum WeatherFillResult: Sendable, Hashable {
    /// It stored `hours` readings: one for each hour the history lacked the weather of, and one for
    /// each it held the weather of without the air quality that the air quality source answered for;
    /// none when it lacked none.
    case filled(hours: Int)
    /// It stored nothing: no location is known yet to ask the weather source about.
    case noLocation
}
