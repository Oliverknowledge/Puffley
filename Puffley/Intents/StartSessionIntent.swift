import AppIntents

/// Starts a vaping session (source `.intent`). Background, no app launch
/// (contract §3). If a session is already open, that one is returned — there is
/// never a second active session (§5), so re-running this is safe.
struct StartSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a Session"
    static let description = IntentDescription(
        "Start a vaping session in Puffley. Puffs you log are grouped into it.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, session, _) = try ActionServices.make()
        _ = try session.start(source: .intent)
        return .result(dialog: "Session started. Puffs you log now are grouped into it.")
    }
}
