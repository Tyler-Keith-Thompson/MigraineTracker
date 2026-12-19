import Foundation

// Written here rather than taken from a package: Apple's frameworks have no sunrise outside
// WeatherKit, which asks a server; Solar (ceeK/Solar), the Swift package for it, takes Core
// Location's coordinate type, which this pure module doesn't import, and uses a simpler almanac
// formula. The NOAA equations are a few lines of arithmetic, and the NOAA calculator's own results
// pin them in the tests.
/// When the sun rises and sets on one day at a place, worked out on the device with the NOAA Global
/// Monitoring Laboratory's solar calculator (its "General Solar Position Calculations", after
/// Jean Meeus, *Astronomical Algorithms*), to within a minute or two away from the poles.
///
/// The day is the place's own solar day: the 24 hours around the moment the sun crosses its
/// meridian. Sunrise and sunset are when the sun's upper edge meets the horizon, refraction
/// included (the sun's centre 0.833° below it). Within the polar circles the sun may not rise or
/// set at all: in a polar day it stays up, and in a polar night it stays down.
struct SolarDay: Hashable {
    /// When the sun rises and sets, or whether it stays up or down all day.
    enum Course: Hashable {
        /// It rises and sets, at these moments.
        case risesAndSets(sunrise: Date, sunset: Date)
        /// It stays above the horizon all day.
        case polarDay
        /// It stays below the horizon all day.
        case polarNight
    }

    /// When the sun rises and sets.
    let course: Course

    /// The solar day at `latitude` and `longitude` in degrees that holds the UTC day starting at
    /// `utcDay` shifted by the longitude: the day whose solar noon falls nearest noon of that UTC
    /// date at the place.
    ///
    /// - Parameters:
    ///   - utcDay: The start of a day of UTC, the date the solar day is for.
    ///   - latitude: Degrees north of the equator, negative to the south, from -90 to 90.
    ///   - longitude: Degrees east of the prime meridian, negative to the west.
    init(utcDay: Date, latitude: Double, longitude: Double) {
        let latitude = latitude * .pi / 180
        // The moment of the place's solar noon, near enough for the sun's place: the day's noon, less
        // the longitude's hours.
        let noonGuess = utcDay.timeIntervalSince1970 + (12 - longitude / 15) * 3_600
        let sun = SunPosition(at: noonGuess)
        // Solar noon in minutes after the UTC day's start.
        let noon = 720 - 4 * longitude - sun.equationOfTime
        let cosine = (cos(90.833 * .pi / 180) - sin(latitude) * sin(sun.declination)) / (cos(latitude) * cos(sun.declination))
        if cosine > 1 {
            course = .polarNight
        } else if cosine < -1 {
            course = .polarDay
        } else {
            // The hour angle of sunrise, in degrees: four minutes a degree.
            let hourAngle = acos(cosine) * 180 / .pi
            course = .risesAndSets(
                sunrise: utcDay.addingTimeInterval((noon - 4 * hourAngle) * 60),
                sunset: utcDay.addingTimeInterval((noon + 4 * hourAngle) * 60)
            )
        }
    }

    /// How long the sun is up, in hours: 24 in a polar day and 0 in a polar night.
    var dayLengthInHours: Double {
        switch course {
        case .risesAndSets(let sunrise, let sunset): sunset.timeIntervalSince(sunrise) / 3_600
        case .polarDay: 24
        case .polarNight: 0
        }
    }

    /// Whether the sun is up at `date`, which falls in this day.
    func isSunUp(at date: Date) -> Bool {
        switch course {
        case .risesAndSets(let sunrise, let sunset): sunrise <= date && date < sunset
        case .polarDay: true
        case .polarNight: false
        }
    }
}

/// Where the sun stands on the sky at a moment, as the NOAA calculator works it out.
private struct SunPosition {
    /// The sun's declination, in radians.
    let declination: Double
    /// The equation of time: how far the sun runs ahead of the clock, in minutes.
    let equationOfTime: Double

    /// The sun's place at `time`, in seconds since 1970.
    init(at time: TimeInterval) {
        // Julian centuries since J2000.0 (2000-01-01 12:00 TT, as UTC near enough).
        let julianDay = time / 86_400 + 2_440_587.5
        let century = (julianDay - 2_451_545) / 36_525
        let radians = Double.pi / 180
        let meanLongitude = (280.46646 + century * (36_000.76983 + century * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = 357.52911 + century * (35_999.05029 - 0.0001537 * century)
        let eccentricity = 0.016708634 - century * (0.000042037 + 0.0000001267 * century)
        let anomaly = meanAnomaly * radians
        let centre = sin(anomaly) * (1.914602 - century * (0.004817 + 0.000014 * century))
            + sin(2 * anomaly) * (0.019993 - 0.000101 * century)
            + sin(3 * anomaly) * 0.000289
        let node = (125.04 - 1_934.136 * century) * radians
        let apparentLongitude = (meanLongitude + centre - 0.00569 - 0.00478 * sin(node)) * radians
        let meanObliquity = 23 + (26 + (21.448 - century * (46.815 + century * (0.00059 - century * 0.001813))) / 60) / 60
        let obliquity = (meanObliquity + 0.00256 * cos(node)) * radians
        declination = asin(sin(obliquity) * sin(apparentLongitude))
        let obliquityTerm = pow(tan(obliquity / 2), 2)
        let longitude = meanLongitude * radians
        let equation = obliquityTerm * sin(2 * longitude)
            - 2 * eccentricity * sin(anomaly)
            + 4 * eccentricity * obliquityTerm * sin(anomaly) * cos(2 * longitude)
            - 0.5 * obliquityTerm * obliquityTerm * sin(4 * longitude)
            - 1.25 * eccentricity * eccentricity * sin(2 * anomaly)
        equationOfTime = 4 * equation / radians
    }
}
