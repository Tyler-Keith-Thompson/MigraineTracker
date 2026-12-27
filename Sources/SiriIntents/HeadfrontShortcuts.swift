#if canImport(AppIntents)
    import AppIntents

    // The build reads these phrases out of the source (Apps/MigraineTracker's `app_intents`), so each is a
    // literal here. No phrase names a kind outside a parameter: "Log a migraine" without one would log the
    // main kind, whatever it is.
    /// The phrases Siri knows once the app is installed, with nothing to set up, which Spotlight,
    /// Shortcuts and the Action button offer too.
    ///
    /// The kinds the person named reach Siri when the app calls `updateAppShortcutParameters()`.
    public struct HeadfrontShortcuts: AppShortcutsProvider {
        public static let shortcutTileColor: ShortcutTileColor = .navy

        public static var appShortcuts: [AppShortcut] {
            AppShortcut(
                intent: LogPainIntent(),
                phrases: [
                    "Log a \(\.$kind) in \(.applicationName)",
                    "Log \(\.$kind) in \(.applicationName)",
                    "Log my \(\.$kind) in \(.applicationName)",
                    "I have a \(\.$kind) in \(.applicationName)",
                    "I have \(\.$kind) in \(.applicationName)",
                    "Log pain in \(.applicationName)",
                    "Log my pain in \(.applicationName)"
                ],
                shortTitle: "Log Pain",
                systemImageName: "plus.circle"
            )
            AppShortcut(
                intent: LogPainIntent(),
                phrases: [
                    "Log \(\.$named) in \(.applicationName)",
                    "Log my \(\.$named) in \(.applicationName)",
                    "I have \(\.$named) in \(.applicationName)"
                ],
                shortTitle: "Log Pain You Named",
                systemImageName: "tag"
            )
            AppShortcut(
                intent: LogEarlierPainIntent(),
                phrases: [
                    "Log an earlier \(\.$kind) in \(.applicationName)",
                    "Log earlier \(\.$kind) in \(.applicationName)",
                    "Log earlier pain in \(.applicationName)"
                ],
                shortTitle: "Log Earlier Pain",
                systemImageName: "clock.arrow.circlepath"
            )
            AppShortcut(
                intent: RiskIntent(),
                phrases: [
                    "What's my migraine risk in \(.applicationName)",
                    "What is my migraine risk in \(.applicationName)",
                    "What's my risk in \(.applicationName)",
                    "What is my risk in \(.applicationName)"
                ],
                shortTitle: "Migraine Risk",
                systemImageName: "exclamationmark.triangle"
            )
            AppShortcut(
                intent: PressureIntent(),
                phrases: [
                    "What's the pressure in \(.applicationName)",
                    "What is the pressure in \(.applicationName)",
                    "What's the air pressure in \(.applicationName)",
                    "What is the air pressure in \(.applicationName)"
                ],
                shortTitle: "Air Pressure",
                systemImageName: "gauge"
            )
        }
    }
#endif
