import Foundation

/// The opt-in in-moment "Talk it through" composer (craving-recommendation
/// contract §8). Exactly ONE composed line per invocation (M2), grounded ONLY in
/// Engine-supplied facts (M6), and always available offline via the deterministic
/// fixture (M1). Reuses the planner's fail-closed discipline.

/// Descriptive pass-rate facts for the moment packet (never causal).
public struct PassRateFacts: Codable, Equatable, Sendable {
    public let passed: Int
    public let total: Int
    public init(passed: Int, total: Int) { self.passed = passed; self.total = total }
}

/// The ONLY facts sent for a moment (contract §8). No raw records, no timestamps.
public struct ClaudeMomentPacket: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let timeWindowLabel: String?
    public let cravingElapsedSeconds: Int
    public let typicalCravingSeconds: Int?
    public let recentPassRate: PassRateFacts?
    public let confidence: RecommendationConfidence

    public init(schemaVersion: Int = ClaudeMomentSchema.request,
                timeWindowLabel: String?, cravingElapsedSeconds: Int,
                typicalCravingSeconds: Int?, recentPassRate: PassRateFacts?,
                confidence: RecommendationConfidence) {
        self.schemaVersion = schemaVersion
        self.timeWindowLabel = timeWindowLabel
        self.cravingElapsedSeconds = cravingElapsedSeconds
        self.typicalCravingSeconds = typicalCravingSeconds
        self.recentPassRate = recentPassRate
        self.confidence = confidence
    }
}

public enum ClaudeMomentSchema { public static let request = 1; public static let response = 1 }

/// The facts a moment line may cite (facts-only, M6). Decoded as an enum so an
/// unknown key fails decoding → fallback.
public enum MomentEvidenceField: String, Codable, Sendable {
    case timeWindow, cravingElapsed, typicalCraving, recentPassRate, confidence
}
public struct MomentEvidenceReference: Codable, Equatable, Sendable {
    public let field: MomentEvidenceField
    public let claim: String
    public init(field: MomentEvidenceField, claim: String) { self.field = field; self.claim = claim }
}

/// Claude's single composed reflect/reframe line (contract §8).
public struct ClaudeMomentResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let line: String
    public let evidenceReferences: [MomentEvidenceReference]
    public init(schemaVersion: Int = ClaudeMomentSchema.response, line: String,
                evidenceReferences: [MomentEvidenceReference]) {
        self.schemaVersion = schemaVersion
        self.line = line
        self.evidenceReferences = evidenceReferences
    }
}

public enum ClaudeMomentValidationError: Error, Equatable, Sendable {
    case schemaMismatch, emptyLine, overLength(String), emptyEvidence
    case citedUnavailableFact(String), controlCharacters, prohibitedLanguage(String)
}

/// Fail-closed validation of a moment line against its packet (contract §8). Runs
/// in-app (defence in depth). Any failure → the deterministic fallback.
public enum ClaudeMomentValidator {
    static let maxLine = 240, maxClaim = 200

    public static func validate(_ r: ClaudeMomentResponse,
                                against packet: ClaudeMomentPacket) -> Result<ClaudeMomentResponse, ClaudeMomentValidationError> {
        guard r.schemaVersion == ClaudeMomentSchema.response else { return .failure(.schemaMismatch) }
        guard !r.line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.emptyLine) }
        guard r.line.count <= maxLine else { return .failure(.overLength("line")) }
        guard !r.evidenceReferences.isEmpty else { return .failure(.emptyEvidence) }
        for ref in r.evidenceReferences {
            if ref.claim.count > maxClaim { return .failure(.overLength("claim")) }
            // Facts-only (M6): may not cite a fact the packet didn't supply.
            switch ref.field {
            case .timeWindow where packet.timeWindowLabel == nil: return .failure(.citedUnavailableFact("timeWindow"))
            case .typicalCraving where packet.typicalCravingSeconds == nil: return .failure(.citedUnavailableFact("typicalCraving"))
            case .recentPassRate where packet.recentPassRate == nil: return .failure(.citedUnavailableFact("recentPassRate"))
            default: break
            }
        }
        let texts = [r.line] + r.evidenceReferences.map(\.claim)
        for s in texts where s.unicodeScalars.contains(where: { $0 != "\n" && $0 != "\t" && $0.properties.generalCategory == .control }) {
            return .failure(.controlCharacters)
        }
        if let v = ProhibitedLanguage.firstViolation(inAny: texts) {
            ClaudeSafetyLog.record(surface: "moment", outcome: .rejected, violation: v, usedFallback: true)
            return .failure(.prohibitedLanguage(v.ruleID))
        }
        return .success(r)
    }
}

/// "Get one grounded line for this moment." Real conformance calls the proxy;
/// the fixture composes deterministically (offline fallback + demo).
public protocol ClaudeMomentClient: Sendable {
    func line(for packet: ClaudeMomentPacket) async throws -> ClaudeMomentResponse
}

/// Deterministic, always-valid, offline composer (M1). The exact same line the
/// app shows when there's no network or the proxy fails.
public struct FixtureClaudeMomentClient: ClaudeMomentClient {
    public init() {}
    public func line(for packet: ClaudeMomentPacket) async throws -> ClaudeMomentResponse {
        ClaudeMomentFixture.response(for: packet)
    }
}

public enum ClaudeMomentFixture {
    public static func response(for p: ClaudeMomentPacket) -> ClaudeMomentResponse {
        // Grounded, calm, non-causal — chosen from the supplied facts.
        if let typical = p.typicalCravingSeconds, p.cravingElapsedSeconds >= typical {
            return ClaudeMomentResponse(
                line: "This one's already lasted longer than most of yours — which usually means you're near the top of the wave, not the start. Just the next few minutes.",
                evidenceReferences: [MomentEvidenceReference(field: .typicalCraving, claim: "It's past your usual craving length.")])
        }
        if let window = p.timeWindowLabel {
            return ClaudeMomentResponse(
                line: "This is usually a heavier stretch for you, around \(window). You don't have to decide about later — only the next few minutes.",
                evidenceReferences: [MomentEvidenceReference(field: .timeWindow, claim: "Your most-recorded window is \(window).")])
        }
        return ClaudeMomentResponse(
            line: "Cravings crest and pass, usually within a few minutes. You don't have to decide anything — just stay with it a little longer.",
            evidenceReferences: [MomentEvidenceReference(field: .confidence, claim: "Based on how cravings typically pass.")])
    }
}
