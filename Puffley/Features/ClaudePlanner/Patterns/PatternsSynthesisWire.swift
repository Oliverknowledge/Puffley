import Foundation

/// The `/v1/patterns` request (personal-patterns contract §7). Carries ONLY the
/// engine's approved findings + exact counts — no raw cravings, no words.
public struct PatternsSynthesisRequest: Codable, Equatable, Sendable {
    public struct Finding: Codable, Equatable, Sendable {
        public let id: String
        public let contextLabel: String
        public let interventionLabel: String?
        public let passed: Int
        public let total: Int
        public let distinctDays: Int
        public let tier: String
    }
    public struct PlansHonoured: Codable, Equatable, Sendable {
        public let followed: Int
        public let partial: Int
        public let preparedTotal: Int
        public let windowLabel: String
    }
    public let schemaVersion: Int
    public let findings: [Finding]
    public let plansHonoured: PlansHonoured?
    public let hardestContextLabel: String?

    public init(report: PersonalPatternsReport, schemaVersion: Int = 1) {
        self.schemaVersion = schemaVersion
        self.findings = report.findings.map {
            Finding(id: $0.id, contextLabel: $0.contextLabel, interventionLabel: $0.interventionLabel,
                    passed: $0.passedCount, total: $0.totalCount, distinctDays: $0.distinctDays,
                    tier: $0.confidence.rawValue)
        }
        self.plansHonoured = report.plansHonoured.map {
            PlansHonoured(followed: $0.followed, partial: $0.partial,
                          preparedTotal: $0.preparedTotal, windowLabel: $0.windowLabel)
        }
        self.hardestContextLabel = report.findings.first { $0.kind == .hardestContext }?.contextLabel
    }
}

public struct PatternsSynthesisResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let overview: String
    public let referencedFindingIDs: [String]
    public init(schemaVersion: Int = 1, overview: String, referencedFindingIDs: [String]) {
        self.schemaVersion = schemaVersion; self.overview = overview; self.referencedFindingIDs = referencedFindingIDs
    }
}

public enum PatternsSynthesisValidationError: Error, Equatable, Sendable {
    case schemaMismatch, emptyOverview, overLength, controlCharacters
    case causalLanguage(String), prohibitedLanguage(String), inventedNumber(String)
    case emptyReferences, unknownFindingID(String)
}

/// Fail-closed, in-app re-validation of a `/v1/patterns` overview (§7), mirroring the
/// server. Observational-only + facts-only: every number must be one the engine supplied.
public enum PatternsSynthesisValidator {
    static let maxOverview = 320
    static let causal = ["works", "caused", "causes", "proved", "proof", "best", "definitely",
                         "because of", "guarantee", "significant", "significance"]

    public static func validate(_ r: PatternsSynthesisResponse,
                                against req: PatternsSynthesisRequest) -> Result<PatternsSynthesisResponse, PatternsSynthesisValidationError> {
        guard r.schemaVersion == 1 else { return .failure(.schemaMismatch) }
        guard !r.overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.emptyOverview) }
        guard r.overview.count <= maxOverview else { return .failure(.overLength) }
        if r.overview.unicodeScalars.contains(where: { $0 != "\n" && $0 != "\t" && $0.properties.generalCategory == .control }) {
            return .failure(.controlCharacters)
        }
        let lower = r.overview.lowercased()
        if let hit = causal.first(where: { lower.contains($0) }) { return .failure(.causalLanguage(hit)) }
        if let v = ProhibitedLanguage.firstViolation(in: r.overview) {
            ClaudeSafetyLog.record(surface: "patterns", outcome: .rejected, violation: v, usedFallback: true)
            return .failure(.prohibitedLanguage(v.ruleID))
        }

        // Facts-only: every integer in the overview must be a supplied number.
        var supplied = Set<Int>()
        for f in req.findings { supplied.insert(f.passed); supplied.insert(f.total); supplied.insert(f.distinctDays) }
        if let h = req.plansHonoured { supplied.insert(h.followed); supplied.insert(h.partial); supplied.insert(h.preparedTotal) }
        for match in lower.matches(of: /\d+/) {
            if let n = Int(match.output), !supplied.contains(n) { return .failure(.inventedNumber(String(n))) }
        }

        guard !r.referencedFindingIDs.isEmpty else { return .failure(.emptyReferences) }
        let ids = Set(req.findings.map(\.id))
        for id in r.referencedFindingIDs where !ids.contains(id) { return .failure(.unknownFindingID(id)) }
        return .success(r)
    }
}
