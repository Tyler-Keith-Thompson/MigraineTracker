/// What a number of a ``FeatureVector`` speaks of, which decides how wide its prior is
/// (``FeaturePrior``).
enum FeatureGroup: Hashable, Sendable {
    /// The weather's sea-level pressure.
    case pressure
    /// The barometer's pressure.
    case barometer
    /// How the weather's pressure, temperature and humidity go on after the hour.
    case weatherAhead
    /// The weather's other conditions but the precipitation.
    case conditions
    case precipitation
    /// The pollutants and the pollen.
    case air
    /// The time of day and week, and the holidays.
    case time
    case daylight
    case travel
    /// How busy the calendar is.
    case calendar
    /// The heart, the breathing, the blood and the body's other measurements.
    case vitals
    /// The steps, the exercise, and the sound and light of the day.
    case activity
    /// What the person ate and drank.
    case diet
    case cycle
    /// The mood and the mindfulness.
    case mind
    case symptoms
    case medication
    case sleep
    /// How much the watch moved.
    case movement
    /// The entries of each kind of pain, the model's own first.
    case loggedPain
    /// What the person noted came before an entry.
    case loggedTriggers

    /// The group of each of a vector's numbers, in the vector's order.
    static let columns: [FeatureGroup] = [
        run(.pressure, 6), run(.barometer, 6), run(.weatherAhead, 10),
        run(.conditions, 28), run(.precipitation, 5), run(.air, 22),
        run(.time, 6), run(.daylight, 4), run(.travel, 3), run(.calendar, 6),
        run(.sleep, 1), run(.vitals, 10), run(.activity, 4), run(.diet, 3), run(.cycle, 2), run(.mind, 1), run(.symptoms, 5), run(.medication, 4),
        run(.sleep, 8), run(.symptoms, 6), run(.cycle, 7), run(.diet, 13), run(.vitals, 15), run(.mind, 8), run(.activity, 1),
        run(.movement, 4),
        run(.loggedPain, 18), run(.loggedTriggers, 9)
    ].flatMap(\.self)

    /// Whether its numbers are what the person logged, which are 0 when there is nothing and are read
    /// as they are, on no scale but their own.
    var isLogged: Bool {
        self == .loggedPain || self == .loggedTriggers
    }

    private static func run(_ group: FeatureGroup, _ count: Int) -> [FeatureGroup] {
        Array(repeating: group, count: count)
    }
}
