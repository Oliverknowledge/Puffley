import Foundation

/// Craving Replay domain model (craving-replay contract §3). One reconstructed
/// timeline event. Every event carries PROVENANCE (`source` + `supportingInputIDs`)
/// so facts and interpretations are never blurred (P-R4). `timestamp` is present
/// ONLY when actually known — Claude-derived lead-up events never carry one (P-R3).

public enum ReplayEventSource: String, Codable, Equatable, Sendable, CaseIterable {
    /// The Engine's own truth — an intervention/outcome/known-time context. Claude
    /// may NEVER emit this.
    case appRecorded
    /// Something the person explicitly said happened ("you walked past the shop").
    case userReported
    /// A cautious reading of their words — visibly tentative, never a fact.
    case claudeInterpretation
}

public enum ReplayEventKind: String, Codable, Equatable, Sendable, CaseIterable {
    case context, thought, feeling, craving, intervention, outcome
}

public enum ReplayConfidence: String, Codable, Equatable, Sendable, CaseIterable {
    case low, medium, high
}

/// The closed provenance vocabulary (contract §2). Every `supportingInputIDs` entry
/// must be one of these; Claude lead-up events may cite only `userText`.
public enum ReplayInputID {
    public static let all: [String] = [
        "timestamp", "timeWindow", "trigger", "interventionUsed", "interventionRecommended",
        "wasPrepared", "planFollowThrough", "delay", "outcome", "userText",
    ]
    /// The only id Claude is allowed to cite (it sees only the ephemeral words).
    public static let claudeAllowed: [String] = ["userText"]
}

public struct CravingReplayEvent: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let order: Int
    public let source: ReplayEventSource
    public let kind: ReplayEventKind
    public let text: String
    /// Only when actually known (app-recorded). `nil` for every Claude lead-up event.
    public let timestamp: Date?
    public let confidence: ReplayConfidence
    /// ⊆ `ReplayInputID.all`, non-empty (P-R4).
    public let supportingInputIDs: [String]

    public init(id: UUID = UUID(), order: Int, source: ReplayEventSource, kind: ReplayEventKind,
                text: String, timestamp: Date? = nil, confidence: ReplayConfidence,
                supportingInputIDs: [String]) {
        self.id = id
        self.order = order
        self.source = source
        self.kind = kind
        self.text = text
        self.timestamp = timestamp
        self.confidence = confidence
        self.supportingInputIDs = supportingInputIDs
    }

    /// A copy at a new order (used by the assembler when merging lead-up + skeleton).
    public func reordered(_ newOrder: Int) -> CravingReplayEvent {
        CravingReplayEvent(id: id, order: newOrder, source: source, kind: kind, text: text,
                           timestamp: timestamp, confidence: confidence,
                           supportingInputIDs: supportingInputIDs)
    }
}

/// One cautious, Engine-approved earlier intervention point (contract §7). Acting on
/// it routes to the EXISTING prepare path; Replay never invents a schedule.
public struct ReplayEarlierPoint: Equatable, Codable, Sendable {
    public let label: String
    public let reason: String
    public init(label: String, reason: String) {
        self.label = label
        self.reason = reason
    }
}

/// The reconstructed moment (contract §3). `isSufficient == false` → the honest
/// "not enough detail yet" state; the UI shows no fabricated narrative (P-R7).
public struct CravingReplay: Equatable, Sendable {
    public let events: [CravingReplayEvent]      // ordered by `order`
    public let observation: String?              // "What Puffley noticed" — may be nil
    public let earlierPoint: ReplayEarlierPoint?
    public let isSufficient: Bool
    public let source: TriggerSource             // .claude when Claude contributed lead-up
    public let promptVersion: Int

    public init(events: [CravingReplayEvent], observation: String?, earlierPoint: ReplayEarlierPoint?,
                isSufficient: Bool, source: TriggerSource, promptVersion: Int) {
        self.events = events
        self.observation = observation
        self.earlierPoint = earlierPoint
        self.isSufficient = isSufficient
        self.source = source
        self.promptVersion = promptVersion
    }

    /// The honest empty reconstruction (contract §4 sufficiency, §8).
    public static let insufficient = CravingReplay(
        events: [], observation: nil, earlierPoint: nil, isSufficient: false,
        source: .onDevice, promptVersion: ReplayPromptVersion.current)
}

/// Kept in lockstep with the server prompt (`replayPrompt.js`). Bump on any change.
public enum ReplayPromptVersion {
    public static let current = 1
}
