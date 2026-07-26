import Foundation

/// The "rule vs. Puffley" transparency model — the thing that makes Claude's
/// necessity legible. For one real-world signal it holds BOTH verdicts, from real
/// logic: what a simple deterministic rule would say (blind to today) and what
/// Claude read across the person's own history (adaptive to today). A rule fires
/// the same way every day; Claude reads which of your days this is — and sometimes
/// decides not to interrupt at all. That difference is the AI doing work no static
/// rule can reproduce.
public struct AgentReasoningComparison: Equatable, Sendable {
    public let placeLabel: String
    /// What the deterministic fallback would surface — identical regardless of the
    /// day's actual character.
    public let ruleLine: String
    /// Whether the simple rule would have fired at all for this context.
    public let ruleWouldAct: Bool
    /// Claude's cross-evidence read of *today* specifically.
    public let claudeRead: String
    /// Claude's honest competing reading, if any.
    public let claudeAlternative: String?
    /// How many of the person's own prior episodes supported vs. pointed the other way.
    public let supportingCount: Int
    public let contradictingCount: Int
    /// Whether Claude proposed the pause, or reasoned that today didn't warrant it
    /// (the "held back where the rule would have fired" moment).
    public let claudeActed: Bool
    /// True when the "Puffley's read" side is illustrative sample content
    /// (a canned example), NOT a live Claude call — e.g. the offline fallback, or the
    /// pre-scripted "held back" illustration. The view shows a visible SAMPLE badge so
    /// it can never be mistaken for a live reading. A genuine live read sets this false.
    public let isSample: Bool

    public init(placeLabel: String, ruleLine: String, ruleWouldAct: Bool,
                claudeRead: String, claudeAlternative: String?,
                supportingCount: Int, contradictingCount: Int, claudeActed: Bool,
                isSample: Bool = false) {
        self.placeLabel = placeLabel
        self.ruleLine = ruleLine
        self.ruleWouldAct = ruleWouldAct
        self.claudeRead = claudeRead
        self.claudeAlternative = claudeAlternative
        self.supportingCount = supportingCount
        self.contradictingCount = contradictingCount
        self.claudeActed = claudeActed
        self.isSample = isSample
    }
}

/// Builds the comparison from real logic: the deterministic fallback's own verdict
/// for `context` plus Claude's validated outcome. No invented content — both sides
/// come from the same paths the production agent uses.
public enum AgentReasoningComparisonBuilder {

    /// The comparison as it stands *before* Claude answers.
    ///
    /// The rule's half needs no network — `DeterministicAgentFallback` is a pure
    /// function of the context — so it can be shown immediately, which is what lets the
    /// screen appear at once instead of after a 6–16 second live call. Claude's half is
    /// deliberately empty here: the view renders its waiting state rather than this
    /// text, and nothing that has not been reasoned is ever put in Claude's voice.
    ///
    /// `evidenceCount` is how many past moments at this place are being weighed. The
    /// device already knows it, and it is the honest thing to show while waiting.
    public static func pending(context: RiskContext, evidenceCount: Int) -> AgentReasoningComparison {
        let ruleProposal = DeterministicAgentFallback.propose(context)
        return AgentReasoningComparison(
            placeLabel: context.placeLabel,
            ruleLine: ruleProposal?.userFacingReason
                ?? "A simple rule would have stayed quiet — it only checks the place and a count.",
            ruleWouldAct: ruleProposal != nil,
            claudeRead: "", claudeAlternative: nil,
            supportingCount: 0, contradictingCount: evidenceCount, claudeActed: false)
    }

    public static func make(context: RiskContext, outcome: AgentProposalOutcome) -> AgentReasoningComparison {
        let ruleProposal = DeterministicAgentFallback.propose(context)
        let ruleLine = ruleProposal?.userFacingReason
            ?? "A simple rule would have stayed quiet — it only checks the place and a count."
        switch outcome {
        case .action(let p):
            return AgentReasoningComparison(
                placeLabel: context.placeLabel, ruleLine: ruleLine,
                ruleWouldAct: ruleProposal != nil,
                claudeRead: p.contextInterpretation, claudeAlternative: p.alternativeInterpretation,
                supportingCount: p.supportingEvidenceIDs.count,
                contradictingCount: p.contradictingEvidenceIDs.count, claudeActed: true)
        case .noAction(let interpretation, let alternative):
            return AgentReasoningComparison(
                placeLabel: context.placeLabel, ruleLine: ruleLine,
                ruleWouldAct: ruleProposal != nil,
                claudeRead: interpretation, claudeAlternative: alternative,
                supportingCount: 0, contradictingCount: 0, claudeActed: false)
        }
    }
}
