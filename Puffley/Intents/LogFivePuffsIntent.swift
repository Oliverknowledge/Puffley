import AppIntents

/// Logs a batch of five puffs (`+5`, estimate). Background, no app launch
/// (contract §3). Marked as an estimate — five is never presented as an exact
/// count (data honesty).
struct LogFivePuffsIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Five Puffs"
    static let description = IntentDescription(
        "Log an estimated five puffs in Puffley without opening the app.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (logging, _, _) = try ActionServices.make()
        let todayCount = try logging.logBatch()
        return .result(dialog: "Logged five puffs (estimate). About \(todayCount) so far today.")
    }
}
