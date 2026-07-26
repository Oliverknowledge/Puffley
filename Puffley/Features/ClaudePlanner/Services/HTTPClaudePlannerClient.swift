import Foundation

/// Reads the proxy base URL. DEBUG can override with `-CLAUDE_PROXY_BASE_URL
/// http://host:port`; otherwise defaults to localhost for the dev proxy. The app
/// never holds an Anthropic key — only this narrow endpoint (contract §0).
public enum ClaudeProxyConfig {
    /// The deployed proxy (Cloudflare Workers). This is what a Release build talks to,
    /// so a shipped app needs no laptop running on the same network.
    public static let productionBaseURL = URL(string: "https://puffley-proxy.puffley-ogs.workers.dev")!

    /// The local proxy, for development.
    public static let localBaseURL = URL(string: "http://localhost:8788")!

    /// **DEBUG keeps talking to localhost; Release talks to the deployed Worker.**
    ///
    /// Splitting on build configuration rather than shipping one URL keeps the
    /// development loop exactly as it was — `scripts/demo-leaving-work.sh`, the
    /// simulator, and every `-CLAUDE_PROXY_BASE_URL` override still point at the
    /// server on this machine — while a Release build reaches the deployed proxy with
    /// no override needed.
    public static var defaultBaseURL: URL {
        #if DEBUG
        localBaseURL
        #else
        productionBaseURL
        #endif
    }

    private static let baseURLDefaultsKey = "claudeProxyBaseURL"
    private static let secretDefaultsKey = "claudeProxySecret"

    /// The `-CLAUDE_PROXY_BASE_URL <url>` launch argument wins AND is persisted, so a
    /// later cold launch from the Home Screen (which carries no arguments) keeps using
    /// the same proxy — needed to test Claude over an ephemeral tunnel on a real
    /// device. Release never sets the argument, so it never persists and stays on the
    /// localhost default (unchanged behaviour).
    public static func baseURL(arguments: [String] = ProcessInfo.processInfo.arguments) -> URL {
        if let i = arguments.firstIndex(of: "-CLAUDE_PROXY_BASE_URL"), i + 1 < arguments.count,
           let url = URL(string: arguments[i + 1]) {
            UserDefaults.standard.set(arguments[i + 1], forKey: baseURLDefaultsKey)
            return url
        }
        // A persisted override is honoured only in DEBUG.
        //
        // It exists so a device can be pointed at a laptop or a tunnel across cold
        // launches, which carry no arguments. Letting it survive into Release made it a
        // trap: a phone that was once pointed at `http://localhost:8788` kept using
        // that value forever, silently ignoring the deployed proxy, and the only
        // symptom was "couldn't reach the service" — with nothing on screen naming the
        // stale URL as the cause. A Release build now always talks to the deployment it
        // shipped with.
        #if DEBUG
        if let stored = UserDefaults.standard.string(forKey: baseURLDefaultsKey),
           let url = URL(string: stored) {
            return url
        }
        #endif
        return defaultBaseURL
    }

    /// Optional shared secret for the proxy's `x-puffley-key` header, read from the
    /// `-CLAUDE_PROXY_SECRET <value>` launch argument. Used ONLY for testing the
    /// proxy over a public tunnel (e.g. a Cloudflare Quick Tunnel), where the
    /// server enforces `PUFFLEY_PROXY_SECRET` instead of its localhost-only guard.
    /// `nil` when the argument is absent — so a normal Release build (which never
    /// sets it) sends no header and is entirely unchanged.
    public static func proxySecret(arguments: [String] = ProcessInfo.processInfo.arguments) -> String? {
        if let i = arguments.firstIndex(of: "-CLAUDE_PROXY_SECRET"), i + 1 < arguments.count {
            let value = arguments[i + 1]
            UserDefaults.standard.set(value, forKey: secretDefaultsKey)
            return value.isEmpty ? nil : value
        }
        // Same rule as the base URL, for the same reason: a secret persisted during
        // testing must not outlive the build that set it. In Release the shipped
        // `bundleSecret` is authoritative, so rotating the proxy secret and rebuilding
        // actually takes effect instead of being shadowed by a stale stored value.
        #if DEBUG
        if let stored = UserDefaults.standard.string(forKey: secretDefaultsKey), !stored.isEmpty {
            return stored
        }
        #endif
        return bundleSecret
    }

    /// The build-time secret, injected into `Info.plist` from `Config/Secrets.xcconfig`
    /// (gitignored). Without it a Release build could not call the deployed proxy at
    /// all, because the Worker requires the key on every request.
    ///
    /// **This is obfuscation, not security, and the distinction matters.** Anyone who
    /// unpacks the shipped binary can read this string. It raises the cost of casually
    /// abusing the API keys the proxy holds; it does not make that impossible. The
    /// mitigations that do the real work are elsewhere: the proxy never returns the
    /// upstream keys, every endpoint validates its packet before spending a token, and
    /// this value is rotatable in one command without shipping a new build to anyone
    /// already running an older one — they simply start failing closed.
    ///
    /// `nil` when the key is absent or still the unexpanded `$(…)` placeholder, which
    /// is what a build with no xcconfig produces. Sending a literal `"$(…)"` would be a
    /// guaranteed 401 that looks like a server fault rather than a missing config.
    private static var bundleSecret: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "PuffleyProxySecret") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }
}

/// Real `ClaudePlannerClient`: posts the evidence packet to the Puffley proxy and
/// returns a validated response. Runs `ClaudeResponseValidator` again in-app
/// (defence in depth, contract §3) so a compromised or buggy proxy still cannot
/// surface an unsafe plan. Every failure maps to a `ClaudePlannerError` the
/// caller turns into the deterministic fallback (§8).
public struct HTTPClaudePlannerClient: ClaudePlannerClient {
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

    public func plan(for packet: PreparationEvidencePacket) async throws -> ClaudePreparationResponse {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/prepare"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
        request.httpBody = try JSONEncoder().encode(packet)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw error.code == .timedOut ? ClaudePlannerError.timeout
                : error.code == .cancelled ? ClaudePlannerError.cancelled
                : ClaudePlannerError.network
        } catch {
            throw ClaudePlannerError.network
        }

        guard let http = response as? HTTPURLResponse else { throw ClaudePlannerError.network }
        guard http.statusCode == 200 else { throw ClaudePlannerError.http(http.statusCode) }

        let decoded: ClaudePreparationResponse
        do {
            decoded = try JSONDecoder().decode(ClaudePreparationResponse.self, from: data)
        } catch {
            throw ClaudePlannerError.decoding
        }

        // Defence in depth: re-validate against the exact packet we sent.
        switch ClaudeResponseValidator.validate(decoded, against: packet) {
        case .success(let valid): return valid
        case .failure(let error): throw ClaudePlannerError.validation(String(describing: error))
        }
    }
}
