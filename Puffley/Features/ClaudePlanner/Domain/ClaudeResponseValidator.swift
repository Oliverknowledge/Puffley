import Foundation

/// Why a Claude response was rejected. Every case routes to the deterministic
/// fallback (§8) — the app never partially trusts a response.
public enum ClaudeValidationError: Error, Equatable, Sendable {
    case schemaMismatch
    case delayNotAllowed
    case offsetOutOfRange
    case unknownReplacementAction
    case unknownEnvironmentalAction
    case emptyEvidenceReferences
    case citedUnavailableComparison
    case overLength(String)
    case controlCharacters
    case prohibitedLanguage(String)
}

/// Fail-closed validation of a decoded `ClaudePreparationResponse` against the
/// exact packet it answered (claude-planner-api-contract §3). Runs both
/// server-side and in the app (defence in depth). Executable values are only
/// ever the typed, validated fields here — never parsed from prose (§3.10).
public enum ClaudeResponseValidator {

    // Length caps (§3.7).
    static let maxPattern = 400, maxPlan = 500, maxCoping = 160, maxClaim = 200, maxLimitation = 200, maxLimitations = 4

    public static func validate(_ r: ClaudePreparationResponse,
                                against packet: PreparationEvidencePacket) -> Result<ClaudePreparationResponse, ClaudeValidationError> {
        guard r.schemaVersion == ClaudeSchema.response else { return .failure(.schemaMismatch) }

        // Executable values against the packet's allowlists (§3.2–§3.4).
        guard packet.currentDelayOptionsMinutes.contains(r.suggestedDelayMinutes) else { return .failure(.delayNotAllowed) }
        guard (0...120).contains(r.suggestedPreparationOffsetMinutes) else { return .failure(.offsetOutOfRange) }
        let replIDs = Set(packet.allowedReplacementActions.map(\.id))
        guard replIDs.contains(r.replacementActionID) else { return .failure(.unknownReplacementAction) }
        if let env = r.environmentalActionID {
            let envIDs = Set(packet.allowedEnvironmentalActions.map(\.id))
            guard envIDs.contains(env) else { return .failure(.unknownEnvironmentalAction) }
        }

        // Evidence references (§3.5–§3.6).
        guard !r.evidenceReferences.isEmpty else { return .failure(.emptyEvidenceReferences) }
        if packet.preparednessComparison == nil,
           r.evidenceReferences.contains(where: { $0.field == .preparednessComparison }) {
            return .failure(.citedUnavailableComparison)
        }

        // Length caps (§3.7).
        if r.patternSummary.count > maxPattern { return .failure(.overLength("patternSummary")) }
        if r.planSummary.count > maxPlan { return .failure(.overLength("planSummary")) }
        if r.copingStatement.count > maxCoping { return .failure(.overLength("copingStatement")) }
        if r.limitations.count > maxLimitations { return .failure(.overLength("limitations")) }
        for l in r.limitations where l.count > maxLimitation { return .failure(.overLength("limitation")) }
        for ref in r.evidenceReferences where ref.claim.count > maxClaim { return .failure(.overLength("claim")) }

        // Plain text only (§3.9) and prohibited-language scan (§3.8, §5).
        let texts = [r.patternSummary, r.planSummary, r.copingStatement] + r.limitations + r.evidenceReferences.map(\.claim)
        for s in texts where hasControlCharacters(s) { return .failure(.controlCharacters) }
        if let v = ProhibitedLanguage.firstViolation(inAny: texts) {
            ClaudeSafetyLog.record(surface: "prepare", outcome: .rejected, violation: v, usedFallback: true)
            return .failure(.prohibitedLanguage(v.ruleID))
        }

        return .success(r)
    }

    /// Control characters other than newline/tab (guards against injected markup
    /// / terminal escapes smuggled through a string).
    private static func hasControlCharacters(_ s: String) -> Bool {
        s.unicodeScalars.contains {
            $0 != "\n" && $0 != "\t" && $0.properties.generalCategory == .control
        }
    }
}
