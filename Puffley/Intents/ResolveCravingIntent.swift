import AppIntents

/// Resolves an in-progress craving delay from its Live Activity buttons —
/// "It passed" (`.resisted`) or "I vaped" (`.gaveIn`). Records the outcome on
/// the exact craving the activity is for, ends the activity, and opens the app
/// so Today and Progress reflect it immediately (the demo's final beat).
///
/// Non-punitive by construction: both outcomes are equal-weight data; the
/// `.gaveIn` copy is supportive, never a failure message (Principle 1).
struct ResolveCravingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Resolve Craving"
    static let description = IntentDescription("Record how a craving delay ended.")
    /// The demo opens the app to show Today + Progress updated on resolve.
    static let openAppWhenRun = true

    @Parameter(title: "Craving") var cravingID: String
    @Parameter(title: "Outcome") var outcomeRaw: String

    init() {}

    init(cravingID: String, outcome: CravingOutcome) {
        self.cravingID = cravingID
        self.outcomeRaw = outcome.rawValue
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, _, craving) = try ActionServices.make()
        let outcome = CravingOutcome(rawValue: outcomeRaw) ?? .resisted
        if let id = UUID(uuidString: cravingID) {
            try craving.record(id, outcome: outcome)
            await LiveActivityController.endCravingDelay(cravingID: id)
        }
        let message: String = outcome == .resisted
            ? "That craving passed — that's real progress."
            : "Thanks for being honest. Noticing the pattern is how it gets easier."
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}
