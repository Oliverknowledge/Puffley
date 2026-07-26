import Foundation

/// The Recovery Strategy layer's client seam. Claude reviews the person's own
/// episode history + current hypotheses and PROPOSES one structured change to their
/// recovery strategy (a `ClaudeTransitionProposal`). The deterministic
/// `RecoveryTransitionValidator` disposes of it — accept / downgrade-to-no-change /
/// reject — and the pure reducer applies it. Claude proposes; the engine decides.
/// This is the same fail-closed contract the closed loop already uses, now driven
/// by a live model instead of the deterministic learner.

/// One prior episode, reduced to coarse categories — the evidence Claude reasons
/// across. `id` is the episode's own id, so a cited reference is always grounded.
public struct StrategyEvidenceItem: Encodable, Sendable {
    public let id: String
    public let descriptor: String
    public let outcome: String
    public let placeLabel: String
    public let hourBucket: String
}

public struct StrategyHypothesisItem: Encodable, Sendable {
    public let id: String
    public let statement: String
    public let confidence: RecoveryConfidence
}

public struct StrategyRequestPacket: Encodable, Sendable {
    public let schemaVersion: Int
    public let evidence: [StrategyEvidenceItem]
    public let hypotheses: [StrategyHypothesisItem]
}

/// The user-facing outcome of one review — observational only. Never surfaces a
/// confidence number; only what Puffley is coming to understand, what changed (or
/// didn't), and what it is still unsure about.
public struct StrategyReviewResult: Equatable, Sendable {
    public let applied: RecoveryTransition
    public let changed: Bool
    public let provenance: String          // Claude's plain observation
    public let uncertainty: String         // Claude's stated unknown
    public let understanding: String?      // the leading hypothesis, post-apply
}

public enum StrategyReviewError: Error, Equatable, Sendable {
    case network, timeout, cancelled, http(Int), decoding
    case rejected(RecoveryTransitionRejection)
}

public protocol StrategyClient: Sendable {
    func review(_ packet: StrategyRequestPacket) async throws -> ClaudeTransitionProposal
}

public enum StrategyReview {
    /// Build the coarse packet from the shared state — only resolved episodes count,
    /// and the evidence IDs are exactly the episode ids (⊆ knownEvidenceIDs).
    public static func packet(from state: PersonalRecoveryState,
                              calendar: Calendar = .current) -> StrategyRequestPacket {
        let evidence: [StrategyEvidenceItem] = state.recentEpisodes.compactMap { ep in
            guard let outcome = AgentContextBuilder.mapOutcome(ep.outcome) else { return nil }
            return StrategyEvidenceItem(
                id: ep.id.uuidString, descriptor: ep.descriptor ?? "unspecified",
                outcome: outcome, placeLabel: ep.placeLabel,
                hourBucket: AgentContextBuilder.hourBucket(ep.localHour))
        }
        let hypotheses = state.hypotheses.filter { $0.status == .active }.map {
            StrategyHypothesisItem(id: $0.id.uuidString, statement: $0.statement, confidence: $0.confidence)
        }
        return StrategyRequestPacket(schemaVersion: PersonalRecoveryState.currentVersion,
                                     evidence: evidence, hypotheses: hypotheses)
    }

    /// Dispose of a proposal via the EXISTING validator + reducer, and build the
    /// observational result. Returns the new state and the result to surface.
    public static func apply(_ proposal: ClaudeTransitionProposal,
                             to state: PersonalRecoveryState)
        -> Result<(PersonalRecoveryState, StrategyReviewResult), RecoveryTransitionRejection> {
        switch RecoveryTransitionValidator.validate(proposal, against: state) {
        case .failure(let rejection):
            return .failure(rejection)
        case .success(let transition):
            let newState = RecoveryStateReducer.apply(transition, to: state)
            let changed: Bool = { if case .noChangeInsufficientEvidence = transition { return false }; return true }()
            let result = StrategyReviewResult(
                applied: transition, changed: changed,
                provenance: proposal.provenance, uncertainty: proposal.uncertainty,
                understanding: newState.hypotheses.filter { $0.status == .active }
                    .max(by: { $0.confidence < $1.confidence })?.statement)
            return .success((newState, result))
        }
    }
}

/// Real client: posts to the proxy's `/v1/strategy` and decodes the proposal. The
/// on-device validator re-checks it, so a bad proxy still can't corrupt the model.
public struct HTTPStrategyClient: StrategyClient {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession? = nil) {
        self.baseURL = baseURL
        self.secret = secret
        if let session { self.session = session } else {
            let c = URLSessionConfiguration.ephemeral
            c.timeoutIntervalForRequest = 20; c.waitsForConnectivity = false
            self.session = URLSession(configuration: c)
        }
    }

    public func review(_ packet: StrategyRequestPacket) async throws -> ClaudeTransitionProposal {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/strategy"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
        request.httpBody = try JSONEncoder().encode(packet)

        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let e as URLError {
            throw e.code == .timedOut ? StrategyReviewError.timeout
                : e.code == .cancelled ? StrategyReviewError.cancelled : StrategyReviewError.network
        } catch { throw StrategyReviewError.network }

        guard let http = response as? HTTPURLResponse else { throw StrategyReviewError.network }
        guard http.statusCode == 200 else { throw StrategyReviewError.http(http.statusCode) }
        do { return try JSONDecoder().decode(ClaudeTransitionProposal.self, from: data) }
        catch { throw StrategyReviewError.decoding }
    }
}
