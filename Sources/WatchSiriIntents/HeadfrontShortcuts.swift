#if canImport(AppIntents)
    import AppIntents

    // The build reads these phrases out of the source (Apps/MigraineTrackerWatch's `app_intents`), so each
    // is a literal here, worded as the iPhone's are (SiriIntents). Siri on the watch takes these words
    // alone: Xcode builds the model that lets it take words near them for the iPhone only.
    /// The phrases Siri on the watch knows once the app is installed, with nothing to set up.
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
