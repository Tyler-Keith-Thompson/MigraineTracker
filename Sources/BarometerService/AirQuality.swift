// Beside PressureReading, which carries it, as WeatherConditions is, until both move to the shared
// model module (MT-26). Plain numbers rather than Measurements: Foundation has no unit of mass per
// volume of air, and each value has one unit only, which its documentation names. Each is optional
// on its own: the air quality source models pollen in Europe alone, and may leave out an hour's
// value for one variable while giving the others.
/// The air at an hour, as the air quality source gives it: the pollutants, the US Air Quality Index
/// and the pollen.
///
/// An air quality with every value `nil` is still an answer: the source was asked and models none
/// of them at the place, as it models no pollen outside Europe.
public struct AirQuality: Sendable, Hashable, Codable {
    /// Particulate matter of diameter under 2.5 micrometers ten meters above the ground, in
    /// micrograms per cubic meter.
    public let pm25: Double?
    /// Particulate matter of diameter under 10 micrometers ten meters above the ground, in
    /// micrograms per cubic meter.
    public let pm10: Double?
    /// The ozone ten meters above the ground, in micrograms per cubic meter.
    public let ozone: Double?
    /// The nitrogen dioxide ten meters above the ground, in micrograms per cubic meter.
    public let nitrogenDioxide: Double?
    /// The US Air Quality Index, the highest of the pollutants' indexes by the EPA's breakpoints: 0
    /// through 50 good, up to 100 moderate, and over 300 hazardous.
    public let usAirQualityIndex: Double?
    /// The alder pollen, in grains per cubic meter.
    public let alderPollen: Double?
    /// The birch pollen, in grains per cubic meter.
    public let birchPollen: Double?
    /// The grass pollen, in grains per cubic meter.
    public let grassPollen: Double?
    /// The mugwort pollen, in grains per cubic meter.
    public let mugwortPollen: Double?
    /// The olive pollen, in grains per cubic meter.
    public let olivePollen: Double?
    /// The ragweed pollen, in grains per cubic meter.
    public let ragweedPollen: Double?

    /// The air quality given, each value `nil` when the source has none for it.
    ///
    /// - Parameters:
    ///   - pm25: Particulate matter under 2.5 micrometers, in micrograms per cubic meter.
    ///   - pm10: Particulate matter under 10 micrometers, in micrograms per cubic meter.
    ///   - ozone: The ozone, in micrograms per cubic meter.
    ///   - nitrogenDioxide: The nitrogen dioxide, in micrograms per cubic meter.
    ///   - usAirQualityIndex: The US Air Quality Index.
    ///   - alderPollen: The alder pollen, in grains per cubic meter.
    ///   - birchPollen: The birch pollen, in grains per cubic meter.
    ///   - grassPollen: The grass pollen, in grains per cubic meter.
    ///   - mugwortPollen: The mugwort pollen, in grains per cubic meter.
    ///   - olivePollen: The olive pollen, in grains per cubic meter.
    ///   - ragweedPollen: The ragweed pollen, in grains per cubic meter.
    public init(
        pm25: Double? = nil,
        pm10: Double? = nil,
        ozone: Double? = nil,
        nitrogenDioxide: Double? = nil,
        usAirQualityIndex: Double? = nil,
        alderPollen: Double? = nil,
        birchPollen: Double? = nil,
        grassPollen: Double? = nil,
        mugwortPollen: Double? = nil,
        olivePollen: Double? = nil,
        ragweedPollen: Double? = nil
    ) {
        self.pm25 = pm25
        self.pm10 = pm10
        self.ozone = ozone
        self.nitrogenDioxide = nitrogenDioxide
        self.usAirQualityIndex = usAirQualityIndex
        self.alderPollen = alderPollen
        self.birchPollen = birchPollen
        self.grassPollen = grassPollen
        self.mugwortPollen = mugwortPollen
        self.olivePollen = olivePollen
        self.ragweedPollen = ragweedPollen
    }
}
