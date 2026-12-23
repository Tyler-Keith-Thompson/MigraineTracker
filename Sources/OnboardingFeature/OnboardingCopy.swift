// Every word the onboarding and its sources screen show, in one place to read and edit. A figure
// here names its study by the short name in Citation.all, where the full reference and its link
// live.

/// A page of the onboarding that explains, with a button on to the next.
///
/// A page that shows figures cites each study by its short name, and the onboarding offers the
/// sources beside it.
struct InformationPage: Hashable {
    /// The SF Symbol drawn above the title.
    let symbol: String
    let title: String
    let paragraphs: [String]
}

extension InformationPage {
    static let weather = InformationPage(
        symbol: "cloud.sun.rain.fill",
        title: "Weather is a common migraine trigger",
        paragraphs: [
            """
            About half of people with migraine name weather as a trigger. In a study of 1,207 people \
            with migraine, 53% did (Kelman 2007).
            """,
            """
            In another study, 62% of people believed weather affected their headaches. When their \
            headache diaries were checked against weather records, 51% were (Prince 2004).
            """
        ]
    )

    static let pressure = InformationPage(
        symbol: "barometer",
        title: "Falling pressure, and it differs for each person",
        paragraphs: [
            """
            Small studies found attacks came more often when the air pressure fell by about 5 to \
            10 hPa (Kimoto 2011, Okuma 2015).
            """,
            """
            Larger diary studies, and a review of many studies, find the effect small overall and \
            different from person to person (Zebenholzer 2011, Li 2025).
            """,
            "That's why Headfront learns your own pattern."
        ]
    )

    static let headfront = InformationPage(
        symbol: "waveform.path.ecg",
        title: "What Headfront does",
        paragraphs: [
            "Headfront records the air pressure where you are.",
            "When a migraine starts, you log it with one tap.",
            "From your own history, it learns when one is likely.",
            "Headfront isn't medical advice and doesn't replace a doctor."
        ]
    )
}

/// A page of the onboarding that explains a permission and asks for it.
struct PermissionPage: Hashable {
    /// The SF Symbol drawn above the title.
    let symbol: String
    let title: String
    let paragraphs: [String]
    /// The button that shows the system's question.
    let allowTitle: String
    let allowHint: String
    /// The button that goes on once the person has answered, on an earlier launch or this one.
    let continueTitle: String
}

// Each page takes the device's name ("iPhone" or "iPad") rather than naming one, as the app runs on
// both; the onboarding reads it from the environment.
extension PermissionPage {
    /// Motion access for the barometer, which only a device with one shows.
    ///
    /// - Parameter deviceName: What the words call this device.
    static func motion(deviceName: String) -> PermissionPage {
        PermissionPage(
            symbol: "gauge.with.dots.needle.33percent",
            title: "Motion access, for the barometer",
            paragraphs: [
                """
                Your \(deviceName) has a barometer that measures the air pressure. iOS counts it as \
                motion data, so Headfront has to ask before reading it.
                """,
                """
                You can say no. Headfront can still use weather data for your area, and you can turn \
                motion access on later in the Settings app.
                """
            ],
            allowTitle: "Allow motion access",
            allowHint: "Shows the \(deviceName)'s question about motion data.",
            continueTitle: "Next"
        )
    }

    /// The location, which says where the pressure comes from on this device.
    ///
    /// - Parameters:
    ///   - deviceName: What the words call this device.
    ///   - hasBarometer: Whether this device has a barometer of its own; without one the pressure
    ///     comes from the weather where the person is and the readings synced from their iPhone.
    static func location(deviceName: String, hasBarometer: Bool) -> PermissionPage {
        PermissionPage(
            symbol: "location.circle.fill",
            title: "Your location, roughly",
            paragraphs: hasBarometer
                ? [
                    """
                    Headfront notes roughly where you are when it reads the air pressure, and gets the \
                    weather for that area. It keeps only a rough area, never your exact spot.
                    """,
                    """
                    You can say no. Headfront still reads the pressure from your \(deviceName), and you \
                    can turn location on later in the Settings app.
                    """
                ]
                : [
                    """
                    This \(deviceName) has no barometer, so Headfront gets the air pressure from the \
                    weather for roughly where you are. It keeps only a rough area, never your exact spot.
                    """,
                    """
                    You can say no. Headfront still shows the pressure readings synced from your iPhone, \
                    if you use Headfront there, and you can turn location on later in the Settings app.
                    """
                ],
            allowTitle: "Allow location",
            allowHint: "Shows the \(deviceName)'s question about sharing your location.",
            continueTitle: "Next"
        )
    }

    // Not a system permission, but the same shape: what's asked, a button to allow, and the one
    // on once it is on. What it lists must match UsageAnalytics' events and what RemoteLogging
    // sends.
    /// Whether the person will share how they use the app.
    ///
    /// - Parameter deviceName: What the words call this device.
    static func analytics(deviceName: String) -> PermissionPage {
        PermissionPage(
            symbol: "chart.bar.fill",
            title: "Help improve Headfront",
            paragraphs: [
                """
                If you turn this on, Headfront notes how you use it: which screens you open, whether \
                you finish this introduction, the units you pick, and whether you turn on sync. When \
                something breaks, it also notes what went wrong.
                """,
                """
                It never notes your migraines or other pain, what came before them, the air pressure, \
                your location, your Health data or your risk.
                """,
                """
                The notes go from this \(deviceName) to PostHog, Sentry and Axiom, the services Headfront uses \
                to see how it's used and what went wrong, with nothing that identifies you. They're never \
                sold.
                """,
                "It's off unless you turn it on, and you can turn it off in Settings."
            ],
            allowTitle: "Share how I use Headfront",
            allowHint: "Turns on notes of how you use Headfront.",
            continueTitle: "Done"
        )
    }
}

/// The words every page's buttons and answers use.
enum OnboardingCopy {
    static let next = "Next"
    static let nextHint = "Shows the next page."
    static let sources = "Sources"
    static let sourcesHint = "Lists the studies these figures come from."
    static let skip = "Skip"
    static let skipHint = "Leaves this introduction."
    static let notNow = "Not now"
    static let notNowHint = "Goes on without asking."
    static let continueHint = "Goes on with your answer."
    static let allowed = "You've allowed this."
    static let refused = "You've said no. To change that, open the Settings app, then Headfront."
    static let analyticsNotNowHint = "Leaves it off."
    static let analyticsGranted = "You've turned this on. To turn it off, open Settings in Headfront."

    static let sourcesTitle = "Sources"
    static let sourcesIntroduction = "Every figure in Headfront comes from one of these studies. Each link opens the study."
    static let back = "Back"
    static let backHint = "Goes back to where you were."

    /// The words on a study's link, and what VoiceOver says for it.
    static func open(_ citation: Citation) -> String {
        "Open \(citation.shortName)"
    }
}
