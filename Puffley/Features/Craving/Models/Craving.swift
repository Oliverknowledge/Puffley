import Foundation

/// Preset delay durations offered on the picker (contract B1). `.standard`
/// is the first-run default; every launch after that prefills from
/// `CravingStore.lastUsedDuration()` (rule 7).
public enum DelayDuration: Int, CaseIterable, Sendable, Codable {
    case two = 2, five = 5, ten = 10, fifteen = 15
    public var minutes: Int { rawValue }
    public static let standard: DelayDuration = .five
}

/// Non-punitive by construction (rule 1): the two cases are equal-weight
/// data — nothing here ranks or annotates `gaveIn` differently from
/// `resisted`.
public enum CravingOutcome: String, Codable, Sendable { case resisted, gaveIn }

/// Whether the user did the support action they had prepared for this moment
/// (personal-patterns contract §2). NEVER a commitment to "not vape" and NEVER a
/// substitute for `outcome` — a user may follow the plan and still vape (P5).
/// `.notApplicable` when the moment wasn't prepared.
public enum PlanFollowThrough: String, Codable, Sendable {
    case followed, partial, notFollowed, notApplicable
}

public struct Craving: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let delayMinutes: Int
    public let startedAt: Date
    public var endedAt: Date?
    public var outcome: CravingOutcome?
    /// Whether this craving's delay was started from a consented "pre-arm" —
    /// the user tapped the scheduled risk-window notification, which opened a
    /// pre-filled delay (recovery-engine contract §6). Additive and defaulted
    /// so existing records and the entire prior flow are unchanged; drives the
    /// descriptive prepared-vs-unprepared comparison only, never a causal claim.
    public var wasPrepared: Bool
    /// The intervention the Recovery Engine recommended, and the one the user
    /// actually used (craving-recommendation contract §6). Additive/defaulted.
    /// These feed per-context per-kind learning; `wasAccepted` is DERIVED, never
    /// stored (M7).
    public var recommendedKind: InterventionKind?
    public var usedKind: InterventionKind?
    /// Whether the user escalated past the first recommendation this episode.
    public var didEscalate: Bool
    /// The situational trigger behind this craving, from the optional "what's making
    /// this harder?" understanding step (craving-understanding contract §7). Additive/
    /// defaulted; the raw words are NEVER stored (U6) — only this category and its
    /// source. Feeds future per-trigger learning; drives no causal claim.
    public var triggerCategory: CravingTrigger?
    public var triggerSource: TriggerSource
    /// Whether the prepared support action was followed (personal-patterns §2, P5).
    /// Additive/defaulted; independent of `outcome`. `.notApplicable` unless prepared.
    public var planFollowThrough: PlanFollowThrough

    /// Derived: the user used the move the engine recommended. `nil` until both
    /// are known. Never persisted (M7).
    public var wasAccepted: Bool? {
        guard let recommendedKind, let usedKind else { return nil }
        return recommendedKind == usedKind
    }

    public init(id: UUID = UUID(), timestamp: Date, delayMinutes: Int,
                startedAt: Date, endedAt: Date? = nil, outcome: CravingOutcome? = nil,
                wasPrepared: Bool = false, recommendedKind: InterventionKind? = nil,
                usedKind: InterventionKind? = nil, didEscalate: Bool = false,
                triggerCategory: CravingTrigger? = nil, triggerSource: TriggerSource = .none,
                planFollowThrough: PlanFollowThrough = .notApplicable) {
        self.id = id
        self.timestamp = timestamp
        self.delayMinutes = delayMinutes
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.outcome = outcome
        self.wasPrepared = wasPrepared
        self.recommendedKind = recommendedKind
        self.usedKind = usedKind
        self.didEscalate = didEscalate
        self.triggerCategory = triggerCategory
        self.triggerSource = triggerSource
        self.planFollowThrough = planFollowThrough
    }
}

/// Pure wall-clock timer (rule 2). `remaining`/`isComplete` are functions of
/// their three arguments only — no accumulated ticks, no captured `Date()`.
/// Backgrounding for the full duration and returning still resolves to
/// 0/true from a single call; a clock jump backward can never push
/// `remaining` above `total` (clamped on both sides).
public enum DelayTimer {
    public static func remaining(startedAt: Date, minutes: Int, now: Date) -> TimeInterval {
        let total = TimeInterval(minutes * 60)
        let elapsed = now.timeIntervalSince(startedAt)
        return min(total, max(0, total - elapsed))
    }
    public static func isComplete(startedAt: Date, minutes: Int, now: Date) -> Bool {
        remaining(startedAt: startedAt, minutes: minutes, now: now) <= 0
    }
}
