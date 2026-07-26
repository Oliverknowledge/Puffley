import AppIntents

/// Starts a craving delay for a chosen number of minutes. Background, no app
/// launch (contract §3). Like `ReportCravingIntent` it creates a craving+delay
/// (contract §2), but lets the user pick the duration.
struct StartCravingDelayIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Craving Delay"
    static let description = IntentDescription(
        "Start a delay of your chosen length to ride out a craving.")
    static let openAppWhenRun = false

    // Default is the standard preset (`DelayDuration.standard` == `.five`);
    // App Intents requires a literal here, so it is written as `5`.
    @Parameter(title: "Minutes", default: 5)
    var minutes: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Start a \(\.$minutes)-minute craving delay")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, _, craving) = try ActionServices.make()
        let clamped = max(1, minutes)
        _ = try craving.startDelay(minutes: clamped)
        return .result(dialog: "A \(clamped)-minute delay has started. Take it slow.")
    }
}
