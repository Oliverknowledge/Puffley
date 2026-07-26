import Foundation

/// The Claude-backed patterns synthesis provider (personal-patterns contract §7).
/// Posts the engine's approved findings to `/v1/patterns`, RE-VALIDATES the overview
/// in-app, and — on ANY failure (network, decode, validation, non-200) — falls back
/// to `PersonalPatternsCopy.overview` via the deterministic provider. Claude only
/// words engine-approved findings; it never calculates, selects, or invents a number.
public struct HTTPPatternsSynthesisProvider: PatternsSynthesisProvider {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession
    private let fallback: PatternsSynthesisProvider

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession? = nil,
                fallback: PatternsSynthesisProvider = DeterministicPatternsSynthesis()) {
        self.baseURL = baseURL
        self.secret = secret
        self.fallback = fallback
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    public func overview(for report: PersonalPatternsReport) async -> String {
        // Nothing to synthesise → the deterministic overview (which handles the empty
        // and cold-start states honestly).
        guard !report.findings.isEmpty || report.plansHonoured != nil else {
            return await fallback.overview(for: report)
        }
        let req = PatternsSynthesisRequest(report: report)
        do {
            var request = URLRequest(url: baseURL.appendingPathComponent("v1/patterns"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
            request.httpBody = try JSONEncoder().encode(req)

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let decoded = try JSONDecoder().decode(PatternsSynthesisResponse.self, from: data)
            switch PatternsSynthesisValidator.validate(decoded, against: req) {
            case .success(let valid): return valid.overview
            case .failure: return await fallback.overview(for: report)
            }
        } catch {
            return await fallback.overview(for: report)
        }
    }
}
