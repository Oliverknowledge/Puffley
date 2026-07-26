import AppIntents
import Foundation

/// Logs puffs the user forgot to record earlier. Always an estimate, stored at
/// the given past time so it lands on its real calendar day. Background, no app
/// launch (contract §3).
struct LogRetroactivePuffIntent: AppIntent {
    static let title: LocalizedStringResource = "Log an Earlier Puff"
    static let description = IntentDescription(
        "Log puffs you forgot to record earlier, at the time they happened.")
    static let openAppWhenRun = false

    @Parameter(title: "How many", default: 1)
    var count: Int

    @Parameter(title: "When", kind: .dateTime)
    var when: Date

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$count) puffs at \(\.$when)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (logging, _, _) = try ActionServices.make()
        try logging.logRetroactive(count: count, at: when)
        let amount = max(1, count)
        return .result(dialog: "Logged \(amount) earlier puff\(amount == 1 ? "" : "s") (estimate).")
    }
}
