import Foundation

/// Why a moment-line request failed. Every case is handled by falling back to the
/// deterministic composed line (craving-recommendation contract §8, M1) — the
/// "Talk it through" composer is an enhancement, never a dependency.
public enum ClaudeMomentError: Error, Equatable, Sendable {
    case network
    case timeout
    case cancelled
    case http(Int)
    case decoding
    case validation(String)
}

/// Real `ClaudeMomentClient`: posts the moment packet to the Puffley proxy's
/// `/v1/moment` endpoint and returns a validated single line. Re-runs
/// `ClaudeMomentValidator` in-app (defence in depth, contract §8) so a
/// compromised or buggy proxy still cannot surface an unsafe or fabricated line.
/// Every failure throws; `CravingState` turns any throw into the deterministic
/// `ClaudeMomentFixture` line (M1) so the moment always resolves offline-safe.
///
/// Reuses `ClaudeProxyConfig` (the same base URL + DEBUG override as the planner
/// client); the app never holds an Anthropic key.
public struct HTTPClaudeMomentClient: ClaudeMomentClient {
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

    public func line(for packet: ClaudeMomentPacket) async throws -> ClaudeMomentResponse {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/moment"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
        request.httpBody = try JSONEncoder().encode(packet)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw error.code == .timedOut ? ClaudeMomentError.timeout
                : error.code == .cancelled ? ClaudeMomentError.cancelled
                : ClaudeMomentError.network
        } catch {
            throw ClaudeMomentError.network
        }

        guard let http = response as? HTTPURLResponse else { throw ClaudeMomentError.network }
        guard http.statusCode == 200 else { throw ClaudeMomentError.http(http.statusCode) }

        let decoded: ClaudeMomentResponse
        do {
            decoded = try JSONDecoder().decode(ClaudeMomentResponse.self, from: data)
        } catch {
            throw ClaudeMomentError.decoding
        }

        // Defence in depth: re-validate against the exact packet we sent.
        switch ClaudeMomentValidator.validate(decoded, against: packet) {
        case .success(let valid): return valid
        case .failure(let error): throw ClaudeMomentError.validation(String(describing: error))
        }
    }
}
