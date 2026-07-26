import Foundation

/// The ephemeral input to a replay (craving-replay contract §2/§5). `rawText` is the
/// person's own words — held in memory only, NEVER persisted (P-R6) — and is `nil`
/// for structured-only replays (opened later from a detail screen). `tinyActions`
/// resolves Tiny Action labels.
public struct ReplayInput: Sendable {
    public let craving: Craving
    public let rawText: String?
    public let tinyActions: [TinyAction]
    public init(craving: Craving, rawText: String?, tinyActions: [TinyAction] = []) {
        self.craving = craving
        self.rawText = rawText
        self.tinyActions = tinyActions
    }
}

/// "Reconstruct this moment." The deterministic conformance is the fail-closed
/// fallback and offline path; the Claude conformance calls `/v1/replay`, re-validates,
/// and falls back to deterministic on ANY failure (contract §5/§6).
public protocol ReplayProvider: Sendable {
    func replay(for input: ReplayInput, now: Date, calendar: Calendar) async -> CravingReplay
}

/// The always-available, offline replay — the engine's structured skeleton only.
/// Never sends anything anywhere; ignores `rawText`.
public struct DeterministicReplayProvider: ReplayProvider {
    public init() {}
    public func replay(for input: ReplayInput, now: Date = Date(), calendar: Calendar = .current) async -> CravingReplay {
        OnDeviceReplayBuilder.build(craving: input.craving, tinyActions: input.tinyActions,
                                    now: now, calendar: calendar)
    }
}

/// The Claude-backed replay provider (contract §5). Posts ephemeral words + approved
/// facts to `/v1/replay`, RE-VALIDATES in-app, and assembles the validated lead-up
/// onto the engine's skeleton. On ANY failure (crisis text, empty text, network,
/// decode, validation, non-200) it falls back to the deterministic replay. Claude
/// only organises the words into lead-up events — it never sets a timestamp,
/// intervention, outcome, or number.
public struct HTTPReplayProvider: ReplayProvider {
    private let baseURL: URL
    private let secret: String?
    private let session: URLSession
    private let fallback: ReplayProvider

    public init(baseURL: URL = ClaudeProxyConfig.baseURL(),
                secret: String? = ClaudeProxyConfig.proxySecret(),
                session: URLSession? = nil,
                fallback: ReplayProvider = DeterministicReplayProvider()) {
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

    public func replay(for input: ReplayInput, now: Date = Date(), calendar: Calendar = .current) async -> CravingReplay {
        // No words → nothing for Claude to organise; deterministic skeleton only.
        let words = input.rawText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !words.isEmpty else { return await fallback.replay(for: input, now: now, calendar: calendar) }
        // Defence in depth: never send crisis text (the caller screens first, too).
        guard !CrisisScreener.isCrisis(words) else { return await fallback.replay(for: input, now: now, calendar: calendar) }
        // Same for a clinical question. The understanding path refuses these
        // on-device and never transmits them; replay reuses the very same stored
        // words, so without this guard those words would reach the network by a
        // side door and the boundary would hold on one path but not the other.
        guard !MedicationScreener.isClinicalQuestion(words) else { return await fallback.replay(for: input, now: now, calendar: calendar) }

        let craving = input.craving
        let req = ReplayRequest(
            userText: words,
            contextLabel: craving.triggerCategory?.rawValue,
            timeLabel: ReplayCopy.timeLabel(for: craving.startedAt, calendar: calendar),
            interventionLabel: craving.usedKind.map { ReplayCopy.interventionLabel(for: $0, tinyActions: input.tinyActions) },
            outcomeLabel: craving.outcome.map { ReplayCopy.outcomeLabel(for: $0) },
            wasPrepared: craving.wasPrepared)

        do {
            var request = URLRequest(url: baseURL.appendingPathComponent("v1/replay"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let secret { request.setValue(secret, forHTTPHeaderField: "x-puffley-key") }
            request.httpBody = try JSONEncoder().encode(req)

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let decoded = try JSONDecoder().decode(ReplayResponse.self, from: data)
            switch ReplayValidator.validate(decoded, against: req) {
            case .success(let leadUp):
                let hasContext = craving.triggerCategory != nil || leadUp.events.contains { $0.kind == .context }
                let observation = leadUp.observation ?? ReplayCopy.deterministicObservation(hasContext: hasContext)
                let earlier = leadUp.earlierPoint ?? OnDeviceReplayBuilder.earlierPoint(for: craving, calendar: calendar)
                return OnDeviceReplayBuilder.assemble(
                    leadUp: leadUp.events, for: craving, tinyActions: input.tinyActions,
                    observation: observation, earlierPoint: earlier,
                    source: .claude, promptVersion: ReplayPromptVersion.current)
            case .failure:
                return await fallback.replay(for: input, now: now, calendar: calendar)
            }
        } catch {
            return await fallback.replay(for: input, now: now, calendar: calendar)
        }
    }
}
