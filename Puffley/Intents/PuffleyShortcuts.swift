import AppIntents

/// Registers Puffley's App Shortcuts so the intents appear in Shortcuts, Spotlight,
/// and can be assigned to the Action Button — and are matched by Siri via the
/// listed phrases. Each phrase includes `\(.applicationName)`, which App Intents
/// requires and reliably matches; nothing here claims free-form NLU (e.g. parsing
/// "log five puffs from an hour ago") that phrase matching does not actually
/// support — the parameterised intents are driven from the Shortcuts UI instead.
struct PuffleyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogPuffIntent(),
            phrases: [
                "Log a puff in \(.applicationName)",
                "Log a \(.applicationName) puff",
                "Add a puff to \(.applicationName)"
            ],
            shortTitle: "Log Puff",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: LogFivePuffsIntent(),
            phrases: [
                "Log five puffs in \(.applicationName)",
                "Log a batch in \(.applicationName)"
            ],
            shortTitle: "Log Five Puffs",
            systemImageName: "plus.square.on.square"
        )
        AppShortcut(
            intent: StartSessionIntent(),
            phrases: [
                "Start a \(.applicationName) session",
                "Start a session in \(.applicationName)"
            ],
            shortTitle: "Start Session",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: EndSessionIntent(),
            phrases: [
                "End my \(.applicationName) session",
                "End the session in \(.applicationName)"
            ],
            shortTitle: "End Session",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: ReportCravingIntent(),
            phrases: [
                "Report a craving in \(.applicationName)",
                "I'm having a craving in \(.applicationName)",
                "Start a \(.applicationName) delay"
            ],
            shortTitle: "Report Craving",
            systemImageName: "hourglass"
        )
    }
}
