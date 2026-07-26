import AppIntents

/// Logs a single puff (`+1`, exact). Runs in the background process while the
/// app is closed — **not** `openAppWhenRun` — so the Action Button / Shortcut
/// path logs without a launch (contract §3). A failed `perform()` throws and is
/// surfaced by the system; it is never silently dropped (§5).
struct LogPuffIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Puff"
    static let description = IntentDescription(
        "Log a single puff in Puffley without opening the app.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (logging, _, _) = try ActionServices.make()
        let todayCount = try logging.logSingle()
        return .result(dialog: "Logged a puff. \(todayCount) so far today.")
    }
}
