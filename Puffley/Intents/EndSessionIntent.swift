import AppIntents

/// Ends the open vaping session, optionally confirming an estimated total.
/// If the estimate exceeds the puffs already logged in the session, the delta
/// is written as one estimated entry; the total is never below what's logged
/// (contract §1). Idempotent — ending when nothing is open is a no-op.
/// Background, no app launch (contract §3).
struct EndSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "End Session"
    static let description = IntentDescription(
        "End your current Puffley session, optionally confirming a total.")
    static let openAppWhenRun = false

    @Parameter(title: "Estimated total puffs")
    var estimatedTotal: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("End session with total \(\.$estimatedTotal)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (_, session, _) = try ActionServices.make()
        let ended = try session.end(estimatedTotal: estimatedTotal)
        let total = try session.loggedPuffCount(inSession: ended.id)
        let mark = ended.isEstimated ? "about " : ""
        return .result(dialog: "Session ended — \(mark)\(total) puff\(total == 1 ? "" : "s").")
    }
}
