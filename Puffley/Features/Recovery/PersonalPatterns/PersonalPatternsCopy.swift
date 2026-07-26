import Foundation

/// Deterministic, observational, denylist-safe copy for Personal Patterns
/// (personal-patterns contract §6, P2). The ONLY source of user-facing strings and
/// the fail-closed fallback for the Claude overview. NEVER causal ("works",
/// "caused", "proved", "best", "definitely"); always "was followed by" / "your
/// records suggest" / "there is not enough information yet".
///
/// Every number a sentence surfaces comes from the finding's own counts (or the
/// summary's) — nothing is invented. `PersonalPatternsCopyFuzzTests` asserts both the
/// denylist-safety and the no-fabrication property across a matrix of inputs.
public enum PersonalPatternsCopy {

    /// The observational finding sentence. Shape depends on the finding kind, but it
    /// is always a description of what *followed* — never a cause or a ranking.
    public static func findingSentence(_ finding: PersonalPatternFinding) -> String {
        switch finding.kind {
        case .contextIntervention, .planFollowThrough:
            let action = finding.interventionLabel ?? "that action"
            return "\(capitalizedFirst(action)) was followed by the craving passing in "
                + "\(finding.passedCount) of \(finding.totalCount) recorded \(finding.contextLabel) moments."

        case .hardestContext:
            return "\(capitalizedFirst(finding.contextLabel)) cravings have been harder lately — "
                + "the craving passed in \(finding.passedCount) of \(finding.totalCount) recorded moments \(defaultRecencyLabel)."

        case .preparedComparison:
            guard let c = finding.comparison else { return "" }
            let base = "In \(c.aLabel), the craving passed in \(c.aPassed) of \(c.aTotal); "
                + "in \(c.bLabel), \(c.bPassed) of \(c.bTotal)."
            if finding.limitationReason == .tiedResults {
                return base + " These have looked similar so far."
            }
            return base
        }
    }

    /// The coverage chip, e.g. "Moderate observation · 9 moments across 8 days".
    public static func coverageChip(_ finding: PersonalPatternFinding) -> String {
        let strength: String
        switch finding.confidence {
        case .moderate: strength = "Moderate observation"
        case .early, .none: strength = "Early observation"
        }
        return "\(strength) · \(finding.totalCount) \(pluralized(finding.totalCount, "moment")) "
            + "across \(finding.distinctDays) \(pluralized(finding.distinctDays, "day"))"
    }

    /// A cold-start line, e.g. "2 more recorded moments before an early observation
    /// about after-work cravings." When the count gate is already met but the moments
    /// sit on too few days, it asks for spread instead of a fabricated count.
    public static func learningLine(_ state: LearningState) -> String {
        if state.attemptsNeeded > 0 {
            return "\(state.attemptsNeeded) more recorded \(pluralized(state.attemptsNeeded, "moment")) "
                + "before an early observation about \(state.contextLabel) cravings."
        }
        return "A few more recorded moments on different days before an early observation "
            + "about \(state.contextLabel) cravings."
    }

    /// The secondary plans-honoured line (§5). Reports follow-through only; it never
    /// hides or stands in for the vaping outcome.
    public static func plansHonouredLine(_ summary: PlansHonouredSummary) -> String {
        var line = "You followed your prepared action in \(summary.followed) of "
            + "\(summary.preparedTotal) recorded prepared \(pluralized(summary.preparedTotal, "moment")) "
            + "\(summary.windowLabel)."
        if summary.partial > 0 {
            line += " \(summary.partial) more \(summary.partial == 1 ? "was" : "were") partly followed."
        }
        return line
    }

    /// The deterministic overview — the fail-closed fallback when Claude is
    /// unavailable/invalid. Built only from the report's approved findings, kept to
    /// one short paragraph (≤ 320 chars, matching the server budget).
    public static func overview(_ report: PersonalPatternsReport) -> String {
        var parts: [String] = []
        for finding in report.findings {
            let sentence = findingSentence(finding)
            guard !sentence.isEmpty else { continue }
            if joinedLength(parts + [sentence]) <= 320 {
                parts.append(sentence)
            }
            if parts.count >= 2 { break }
        }
        if let plans = report.plansHonoured {
            let line = plansHonouredLine(plans)
            if joinedLength(parts + [line]) <= 320 { parts.append(line) }
        }
        if parts.isEmpty, let first = report.learning.first {
            let line = learningLine(first)
            if joinedLength([line]) <= 320 { parts.append(line) }
        }
        if parts.isEmpty {
            return "There is not enough information yet for Puffley to note a pattern. "
                + "Keep leaning on whatever helps you in the moment."
        }
        return parts.joined(separator: " ")
    }

    /// The "How was this calculated?" body — plain-language method + the selection-bias
    /// caveat (interventions were recommended, not randomised) + the observational limit.
    public static func howCalculatedBody() -> String {
        "Puffley groups the cravings you recorded by what was going on and what you tried, "
        + "then counts how often the craving passed afterward. An observation only appears once "
        + "there are enough recorded moments spread across several days — small samples stay quiet. "
        + "These were the moments you happened to record, and the actions were suggested rather than "
        + "chosen at random, so this describes what tended to follow, not what made the difference. "
        + "Where two things look close, they are shown side by side, never ranked."
    }

    /// The one-line observational disclaimer shown on findings.
    public static func observationalDisclaimer() -> String {
        "These are observations from your own records, not statements about what made the difference."
    }

    // MARK: - Helpers

    private static let defaultRecencyLabel = "over the past two weeks"

    private static func capitalizedFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }

    private static func pluralized(_ count: Int, _ singular: String) -> String {
        count == 1 ? singular : singular + "s"
    }

    private static func joinedLength(_ parts: [String]) -> Int {
        parts.joined(separator: " ").count
    }
}
