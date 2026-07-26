import Foundation

/// Why a plan request failed. Every case is handled by falling back to the
/// deterministic preparation offer (claude-planner-api-contract §8) — Claude is
/// an enhancement, never a dependency.
public enum ClaudePlannerError: Error, Equatable, Sendable {
    case notConsented
    case network
    case timeout
    case http(Int)
    case decoding
    case validation(String)
    case refusal
    case cancelled
}

/// Abstracts "get a validated plan for this evidence packet". The real
/// conformance (`HTTPClaudePlannerClient`) calls the Puffley proxy; the fixture
/// conformance returns a deterministic, contract-valid response for previews,
/// offline demos, and tests. State/UI depend only on this protocol.
public protocol ClaudePlannerClient: Sendable {
    func plan(for packet: PreparationEvidencePacket) async throws -> ClaudePreparationResponse
}

/// Deterministic, always-contract-valid response derived from the packet's own
/// facts — so every number matches the evidence and no fabricated statistic can
/// appear. Doubles as the offline fallback content, the SwiftUI preview content,
/// and the test baseline. Never random.
public struct FixtureClaudePlannerClient: ClaudePlannerClient {
    public init() {}
    public func plan(for packet: PreparationEvidencePacket) async throws -> ClaudePreparationResponse {
        ClaudePreparationFixture.response(for: packet)
    }
}

public enum ClaudePreparationFixture {
    public static func response(for p: PreparationEvidencePacket) -> ClaudePreparationResponse {
        let replacement = p.allowedReplacementActions.first ?? AllowedAction(id: "cold-drink", label: "Have a cold drink")
        let environmental = p.allowedEnvironmentalActions.first
        let offset = 10

        let pattern = "You've logged more events between \(p.timeWindowLabel) than in any other two-hour "
            + "period — \(p.topBucketCount) of them across \(p.distinctTopBucketDays) separate days. "
            + "That's enough for Puffley to help you get ready for that stretch."

        var plan = "About \(offset) minutes before \(p.timeWindowLabel) begins, start a "
            + "\(p.selectedDefaultDelayMinutes)-minute delay. \(replacement.label) as your first move"
        if let environmental { plan += ", and \(lowercasedFirst(environmental.label))." } else { plan += "." }

        var refs = [
            EvidenceReference(field: .timeWindow, claim: "Your most-recorded window is \(p.timeWindowLabel)."),
            EvidenceReference(field: .topBucketCount, claim: "\(p.topBucketCount) events fell in that window."),
            EvidenceReference(field: .distinctTopBucketDays, claim: "They spanned \(p.distinctTopBucketDays) separate days."),
        ]
        if p.confidence == .established {
            refs.append(EvidenceReference(field: .confidence, claim: "Puffley has steady evidence for this window."))
        }

        var limitations = [
            "Puffley describes what you logged, not why.",
            "This is a pattern in your data, not a statement about the future.",
        ]
        if p.confidence == .tentative { limitations.append("The evidence for this window is still early.") }

        return ClaudePreparationResponse(
            schemaVersion: ClaudeSchema.response,
            patternSummary: pattern,
            planSummary: plan,
            suggestedPreparationOffsetMinutes: offset,
            suggestedDelayMinutes: p.selectedDefaultDelayMinutes,
            replacementActionID: replacement.id,
            environmentalActionID: environmental?.id,
            copingStatement: "This feeling will pass whether or not you vape — you can just wait it out.",
            evidenceReferences: refs,
            limitations: limitations)
    }

    private static func lowercasedFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.lowercased() + s.dropFirst()
    }
}
