import Foundation

/// The `/v1/replay` request (craving-replay contract §5). Carries the EPHEMERAL words
/// plus already-known app facts and the allowed vocabularies. No id, no timestamp, no
/// history. Sent only when `userText` is non-empty and consent is on.
public struct ReplayRequest: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let userText: String
    public let contextLabel: String?
    public let timeLabel: String?
    public let interventionLabel: String?
    public let outcomeLabel: String?
    public let wasPrepared: Bool
    public let allowedEventKinds: [String]
    public let allowedSources: [String]
    public let allowedInputIDs: [String]

    public init(userText: String, contextLabel: String?, timeLabel: String?,
                interventionLabel: String?, outcomeLabel: String?, wasPrepared: Bool,
                schemaVersion: Int = 1) {
        self.schemaVersion = schemaVersion
        self.userText = userText
        self.contextLabel = contextLabel
        self.timeLabel = timeLabel
        self.interventionLabel = interventionLabel
        self.outcomeLabel = outcomeLabel
        self.wasPrepared = wasPrepared
        // Claude may only produce lead-up kinds, tentative sources, and cite the words.
        self.allowedEventKinds = ["context", "thought", "feeling"]
        self.allowedSources = ["userReported", "claudeInterpretation"]
        self.allowedInputIDs = ReplayInputID.claudeAllowed
    }
}

/// One event in Claude's `/v1/replay` reply. Custom decoding records whether a
/// `timestamp` key was present at all — Claude supplying ANY timestamp is an invented
/// time and is rejected (contract §6, P-R3).
public struct ReplayResponseEvent: Codable, Equatable, Sendable {
    public let kind: ReplayEventKind
    public let source: ReplayEventSource
    public let text: String
    public let confidence: ReplayConfidence
    public let supportingInputIDs: [String]
    public let timestampWasProvided: Bool

    enum CodingKeys: String, CodingKey { case kind, source, text, confidence, supportingInputIDs, timestamp }

    public init(kind: ReplayEventKind, source: ReplayEventSource, text: String,
                confidence: ReplayConfidence, supportingInputIDs: [String],
                timestampWasProvided: Bool = false) {
        self.kind = kind; self.source = source; self.text = text
        self.confidence = confidence; self.supportingInputIDs = supportingInputIDs
        self.timestampWasProvided = timestampWasProvided
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(ReplayEventKind.self, forKey: .kind)
        source = try c.decode(ReplayEventSource.self, forKey: .source)
        text = try c.decode(String.self, forKey: .text)
        confidence = try c.decode(ReplayConfidence.self, forKey: .confidence)
        supportingInputIDs = try c.decode([String].self, forKey: .supportingInputIDs)
        timestampWasProvided = c.contains(.timestamp)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(source, forKey: .source)
        try c.encode(text, forKey: .text)
        try c.encode(confidence, forKey: .confidence)
        try c.encode(supportingInputIDs, forKey: .supportingInputIDs)
    }
}

public struct ReplayEarlierPointWire: Codable, Equatable, Sendable {
    public let label: String
    public let reason: String
    public init(label: String, reason: String) { self.label = label; self.reason = reason }
}

public struct ReplayResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let events: [ReplayResponseEvent]
    public let observation: String?
    public let suggestedEarlierPoint: ReplayEarlierPointWire?

    public init(schemaVersion: Int = 1, events: [ReplayResponseEvent],
                observation: String?, suggestedEarlierPoint: ReplayEarlierPointWire?) {
        self.schemaVersion = schemaVersion
        self.events = events
        self.observation = observation
        self.suggestedEarlierPoint = suggestedEarlierPoint
    }
}

/// The validated lead-up (Claude's contribution only). The engine assembles it onto
/// the app-recorded skeleton (contract §3).
public struct ValidatedReplayLeadUp: Equatable, Sendable {
    public let events: [CravingReplayEvent]
    public let observation: String?
    public let earlierPoint: ReplayEarlierPoint?
}

public enum ReplayValidationError: Error, Equatable, Sendable {
    case schemaMismatch, tooManyEvents, emptyText, textTooLong, controlCharacters
    case kindNotAllowed(String), sourceNotAllowed(String)
    case emptyProvenance, provenanceNotAllowed(String), inventedTimestamp
    case badConfidence, causalLanguage(String), prohibitedLanguage(String)
    case observationTooLong, earlierLabelTooLong, earlierReasonTooLong
}

/// Fail-closed, in-app re-validation of a `/v1/replay` response (contract §6),
/// mirroring the server EXACTLY. Any failure → the caller shows the deterministic
/// replay. Claude contributes lead-up only; the engine owns timestamps/interventions.
public enum ReplayValidator {
    static let maxEvents = 6
    static let maxText = 160
    static let maxObservation = 200
    static let maxLabel = 60
    static let maxReason = 200

    /// Causal / attribution language forbidden anywhere (P-R2). Kept in sync with
    /// `replayValidate.js`.
    static let causal = ["caused", "causes", "because", "the trigger was", "started when",
                         "made you", "proves", "proved", "led to", "leads to", "due to",
                         "this is why", "the reason was"]

    public static func validate(_ r: ReplayResponse,
                                against req: ReplayRequest) -> Result<ValidatedReplayLeadUp, ReplayValidationError> {
        guard r.schemaVersion == 1 else { return .failure(.schemaMismatch) }
        guard r.events.count <= maxEvents else { return .failure(.tooManyEvents) }

        let allowedKinds = Set(req.allowedEventKinds)
        let allowedSources = Set(req.allowedSources)
        let allowedIDs = Set(req.allowedInputIDs)

        var leadUp: [CravingReplayEvent] = []
        for (i, e) in r.events.enumerated() {
            let trimmed = e.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .failure(.emptyText) }
            guard e.text.count <= maxText else { return .failure(.textTooLong) }
            if hasControl(e.text) { return .failure(.controlCharacters) }
            guard allowedKinds.contains(e.kind.rawValue) else { return .failure(.kindNotAllowed(e.kind.rawValue)) }
            guard allowedSources.contains(e.source.rawValue) else { return .failure(.sourceNotAllowed(e.source.rawValue)) }
            guard !e.timestampWasProvided else { return .failure(.inventedTimestamp) }
            guard !e.supportingInputIDs.isEmpty else { return .failure(.emptyProvenance) }
            for id in e.supportingInputIDs where !allowedIDs.contains(id) {
                return .failure(.provenanceNotAllowed(id))
            }
            if let hit = causalHit(in: e.text) { return .failure(.causalLanguage(hit)) }
            if let v = ProhibitedLanguage.firstViolation(in: e.text) {
                ClaudeSafetyLog.record(surface: "replay", outcome: .rejected, violation: v, usedFallback: true)
                return .failure(.prohibitedLanguage(v.ruleID))
            }
            leadUp.append(CravingReplayEvent(order: i, source: e.source, kind: e.kind, text: e.text,
                                             timestamp: nil, confidence: e.confidence,
                                             supportingInputIDs: e.supportingInputIDs))
        }

        var observation: String? = nil
        if let obs = r.observation?.trimmingCharacters(in: .whitespacesAndNewlines), !obs.isEmpty {
            guard obs.count <= maxObservation else { return .failure(.observationTooLong) }
            if hasControl(obs) { return .failure(.controlCharacters) }
            if let hit = causalHit(in: obs) { return .failure(.causalLanguage(hit)) }
            if let v = ProhibitedLanguage.firstViolation(in: obs) {
                ClaudeSafetyLog.record(surface: "replay", outcome: .rejected, violation: v, usedFallback: true)
                return .failure(.prohibitedLanguage(v.ruleID))
            }
            observation = obs
        }

        var earlier: ReplayEarlierPoint? = nil
        if let p = r.suggestedEarlierPoint {
            guard p.label.count <= maxLabel else { return .failure(.earlierLabelTooLong) }
            guard p.reason.count <= maxReason else { return .failure(.earlierReasonTooLong) }
            if hasControl(p.label) || hasControl(p.reason) { return .failure(.controlCharacters) }
            for s in [p.label, p.reason] {
                if let hit = causalHit(in: s) { return .failure(.causalLanguage(hit)) }
                if let v = ProhibitedLanguage.firstViolation(in: s) {
                ClaudeSafetyLog.record(surface: "replay", outcome: .rejected, violation: v, usedFallback: true)
                return .failure(.prohibitedLanguage(v.ruleID))
            }
            }
            earlier = ReplayEarlierPoint(label: p.label, reason: p.reason)
        }

        return .success(ValidatedReplayLeadUp(events: leadUp, observation: observation, earlierPoint: earlier))
    }

    static func causalHit(in text: String) -> String? {
        let lower = text.lowercased()
        return causal.first { lower.contains($0) }
    }
    static func hasControl(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0 != "\n" && $0 != "\t" && $0.properties.generalCategory == .control }
    }
}
