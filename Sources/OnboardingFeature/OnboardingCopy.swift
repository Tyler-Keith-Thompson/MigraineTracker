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
    /// What VoiceOver says "Not now" does.
    var notNowHint = OnboardingCopy.notNowHint
    /// What the page says once the person has allowed it.
    var allowedWords = OnboardingCopy.allowed
    /// What the page says once the person has refused it, or once it can't be.
    var refusedWords = OnboardingCopy.refused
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
                you finish this introduction, the units you pick, and whether you turn on sync or let \
                Headfront use your calendar, Health data or medications. When something breaks, it \
                also sends a crash report or an error log of what went wrong, and at times it notes more \
                of what Headfront does, such as how long its work takes.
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
            allowHint: "Turns on notes of how you use Headfront, crash reports and error logs.",
            continueTitle: "Next"
        )
    }

    // The question MigraineRiskService asks when a risk turns high needs the permission; Home's
    // "Notify me" asks for the same. The forecast's notice has its own switch in Settings, with a
    // caution beside it, so this page only names it.
    /// Notifications, for the question when a risk turns high.
    ///
    /// - Parameter deviceName: What the words call this device.
    static func notifications(deviceName: String) -> PermissionPage {
        PermissionPage(
            symbol: "bell.badge.fill",
            title: "Notifications when your risk is high",
            paragraphs: [
                """
                When your risk turns high, Headfront asks whether you're having a migraine. Each \
                answer helps it learn your own pattern.
                """,
                """
                It asks once a day at most, and never in your quiet hours. In Settings you can also ask \
                to be told when the forecast looks like your migraine days.
                """,
                "You can say no. Your risk still shows on Home, and you can turn notifications on later in the Settings app."
            ],
            allowTitle: "Allow notifications",
            allowHint: "Shows the \(deviceName)'s question about notifications.",
            continueTitle: "Next"
        )
    }

    /// The Health data the predictions learn from, in the words of Settings' Health section.
    ///
    /// - Parameter deviceName: What the words call this device.
    static func health(deviceName: String) -> PermissionPage {
        PermissionPage(
            symbol: "heart.text.square.fill",
            title: "Your Health data, for predictions",
            paragraphs: [
                """
                Headfront can learn whether your sleep, heart, activity, cycle and mood come before your \
                pain. It reads them from the Health app on this \(deviceName) and keeps nothing.
                """,
                """
                Health asks about each kind of data, and you pick which to share. You can say no to all \
                of them, and change your answer later in the Health app.
                """
            ],
            allowTitle: "Use your Health data for predictions",
            allowHint: "Asks to read your sleep, heart, activity, cycle and mood from the Health app.",
            continueTitle: "Next",
            allowedWords: "Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app.",
            refusedWords: "This device keeps no Health data."
        )
    }

    /// The medications the predictions learn from, in the words of Settings' medication section.
    static let medications = PermissionPage(
        symbol: "pills.fill",
        title: "Your medications, for predictions",
        paragraphs: [
            """
            Headfront can learn whether the doses you log in the Health app come before your pain. \
            You pick which medications it reads, and it keeps nothing.
            """,
            "It only reads the doses you log, and never writes one. You can pick none, and change which later in Settings."
        ],
        allowTitle: "Use your medications for predictions",
        allowHint: "Shows the Health app's list of your medications to pick from.",
        continueTitle: "Next",
        allowedWords: "Headfront reads the doses of the medications you share. To change which, open Settings in Headfront.",
        refusedWords: "This device keeps no Health data."
    )

    /// How busy the person's calendar is, in the words of Settings' calendar section.
    ///
    /// - Parameter deviceName: What the words call this device.
    static func calendar(deviceName: String) -> PermissionPage {
        PermissionPage(
            symbol: "calendar",
            title: "Your calendar, how busy it is",
            paragraphs: [
                """
                Headfront can learn whether busy days come before your pain. It reads only how busy each \
                day is, on this \(deviceName), and never what's on it.
                """,
                "You can say no, and turn it on later in the Settings app."
            ],
            allowTitle: "Use your calendar",
            allowHint: "Shows the \(deviceName)'s question about your calendar.",
            continueTitle: "Next"
        )
    }

    // Not a permission: sync is on until the person turns it off, so the page's main button keeps
    // it on and "Not now" turns it off, as Settings' switch does.
    /// Sync with the person's other devices, in the words of Settings' sync section.
    ///
    /// - Parameter deviceName: What the words call this device.
    static func sync(deviceName: String) -> PermissionPage {
        PermissionPage(
            symbol: "icloud.fill",
            title: "Sync with your other devices",
            paragraphs: [
                """
                Keeps your log and pressure history the same on each device signed in to your iCloud \
                account, sealed so only your devices can read them.
                """,
                """
                It's on unless you turn it off. Without it, your log and history stay on this \
                \(deviceName), and you can turn it on later in Settings.
                """
            ],
            allowTitle: "Keep sync on",
            allowHint: "Goes on with sync on.",
            continueTitle: "Next",
            notNowHint: "Turns sync off.",
            refusedWords: "Sync is off. To turn it on, open Settings in Headfront."
        )
    }
}

/// The page that asks which kind of pain the one-tap button logs.
enum MainKindPageCopy {
    static let symbol = "hand.tap.fill"
    static let title = "Your main kind of pain"
    static let paragraphs = [
        "The large button on Home and on your watch logs it with one tap. Pick the kind you have most.",
        "You can change it, or name another kind, in Settings."
    ]
    static let notNowHint = "Keeps the kind picked now."
    static func pickHint(_ title: String) -> String {
        "Makes \(title.lowercased()) your main kind of pain."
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
    static let syncStillOn = "That didn't work, so sync is still on. Tap Not now to try again, or keep it on and turn it off later in Settings."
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
