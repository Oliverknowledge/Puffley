import AppIntents

/// One-tap "I'm having a craving": opens Puffley into the craving flow so the
/// person lands in the supportive delay — the same experience as tapping "I'm
/// having a craving" in the app. This is the intent the Action Button runs.
///
/// It opens the app (unlike the silent logging intents) because a craving is a
/// moment to be *with* the person, not a thing to log in the background: the flow
/// offers the delay timer, the optional "what's making this harder?", and the
/// close. The craving record itself is created inside the flow when the delay
/// starts (contract §2), so nothing is written until the person actually begins.
/// Non-punitive — nothing here frames the craving as a failure.
struct ReportCravingIntent: AppIntent {
    static let title: LocalizedStringResource = "Report a Craving"
    static let description = IntentDescription(
        "Open Puffley and start a short delay to give yourself some space.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        ActionButtonHandoff.request()
        return .result(dialog: "Opening Puffley — let's take a moment together.")
    }
}
