import Foundation

/// The Real-World Recovery Agent's Claude client seam. The app calls this with a
/// coarse on-device context + the evidence catalogue; it returns Claude's
/// *reasoned* outcome (an action, or an explicit no-action) or throws. Every throw
/// is the offline/fail-closed path: the caller then tries the deterministic
/// fallback, so no network dependency can break the loop.
public protocol AgentProposalClient: Sendable {
    func propose(context: RiskContext, evidence: [AgentEvidenceItem]) async throws -> AgentProposalOutcome
}

/// Why an agent proposal request failed. Each maps to the offline path (the caller
/// runs `DeterministicAgentFallback`), so the agent still behaves — just without
/// Claude's cross-evidence reasoning.
public enum AgentProposalClientError: Error, Equatable, Sendable {
    case network
    case timeout
    case cancelled
    case http(Int)
    case decoding
    case rejected(AgentProposalRejection)
}

/// The wire request posted to the proxy's `/v1/agent`. Only coarse, user-sourced
/// categories cross the boundary — never coordinates or free text.
private struct AgentRequestPacket: Encodable {
    let signal: String
    let placeLabel: String
    let localHour: Int
    let weekday: Int
    let todayDescriptor: String
    let priorCravingsInContext: Int
    let preparation: String
    let preparedDelayMinutes: Int?
    let recentResisted: Int
    let recentLapsed: Int
    let evidence: [AgentEvidenceItem]
}

/// Real client: posts to the Puffley proxy's `/v1/agent`, decodes the wire
/// proposal, and re-runs `AgentProposalValidator.validateOutcome` in-app (defence
/// in depth) so a compromised or buggy proxy still cannot surface an ungrounded or
/// coercive nudge. Reuses `ClaudeProxyConfig` (same base URL + secret as the other
/// endpoints); the app never holds an Anthropic key.
public struct HTTPAgentProposalClient: AgentProposalClient {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession? = nil) {
        self.baseURL = baseURL
        self.secret = secret
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    public func propose(context: RiskContext,
                        evidence: [AgentEvidenceItem]) async throws -> AgentProposalOutcome {
        let packet = AgentRequestPacket(
            signal: context.signal.rawValue,
            placeLabel: context.placeLabel,
            localHour: context.localHour,
            weekday: context.weekday,
            todayDescriptor: context.todayDescriptor,
            priorCravingsInContext: context.priorCravingsInContext,
            preparation: context.preparation.rawValue,
            preparedDelayMinutes: context.preparedDelayMinutes,
            recentResisted: context.recentResisted,
            recentLapsed: context.recentLapsed,
            evidence: evidence)

        var request = URLRequest(url: baseURL.appendingPathComponent("v1/agent"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
        request.httpBody = try JSONEncoder().encode(packet)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw error.code == .timedOut ? AgentProposalClientError.timeout
                : error.code == .cancelled ? AgentProposalClientError.cancelled
                : AgentProposalClientError.network
        } catch {
            throw AgentProposalClientError.network
        }

        guard let http = response as? HTTPURLResponse else { throw AgentProposalClientError.network }
        guard http.statusCode == 200 else { throw AgentProposalClientError.http(http.statusCode) }

        let wire: AgentProposalWire
        do {
            wire = try JSONDecoder().decode(AgentProposalWire.self, from: data)
        } catch {
            throw AgentProposalClientError.decoding
        }

        // Defence in depth: re-validate against the exact context we sent, so
        // grounding + prohibited-language checks run on-device too.
        switch AgentProposalValidator.validateOutcome(wire, context: context) {
        case .success(let outcome): return outcome
        case .failure(let rejection): throw AgentProposalClientError.rejected(rejection)
        }
    }
}
