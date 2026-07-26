import Foundation

/// Real-World Recovery Agent — the signal schema (frozen contract).
///
/// The agent turns a real-world moment into a *locally-derived* signal and a
/// coarse, structured context BEFORE anything leaves the device. Claude only ever
/// sees the derived signal + this coarse context — never raw coordinates, never a
/// place name the user didn't choose, never a precise history. This is the
/// privacy boundary of the whole feature (`docs/real-world-agent-contract.md`).

/// A locally-derived real-world signal. The device converts a geofence
/// transition (or a manual / simulated trigger) into one of these named facts;
/// the raw location never travels further. Semantic place meaning ("work") comes
/// only from a *user-confirmed* label, never inferred as fact.
public enum RiskSignal: String, Equatable, Sendable, Codable, CaseIterable {
    /// The user left a region they themselves labelled (e.g. "work").
    case leftSavedWorkRegion
    /// The user entered a region they themselves marked as a trigger area.
    case enteredUserMarkedTriggerArea
    /// A commute-like movement began (motion + time), user opted in.
    case commuteStarted
    /// The user arrived at a region they labelled "home".
    case arrivedHome

    /// Whether this signal is sourced from location (so it needs location
    /// permission). Kept here so the policy never has to special-case strings.
    public var requiresLocationPermission: Bool {
        switch self {
        case .leftSavedWorkRegion, .enteredUserMarkedTriggerArea, .arrivedHome: true
        case .commuteStarted: false   // motion/time sourced
        }
    }
}

/// A three-level confidence, ordered so the policy can threshold it.
public enum AgentConfidence: String, Equatable, Sendable, Codable, Comparable {
    case low, medium, high
    private var rank: Int { switch self { case .low: 0; case .medium: 1; case .high: 2 } }
    public static func < (l: Self, r: Self) -> Bool { l.rank < r.rank }
}

/// Whether the user has a saved preparation plan ready to run.
public enum PreparationStatus: String, Equatable, Sendable, Codable {
    case prepared      // a saved plan exists and can be started
    case unprepared    // no plan yet
}

/// The one action v1 of the agent is allowed to propose. The allowlist is a
/// closed enum on purpose: Claude can *name* only these; anything else fails to
/// decode and is rejected. Future actions (route hand-off, recovery scene) are
/// deliberately NOT here until they've been through the same contract review.
public enum AgentActionID: String, Equatable, Sendable, Codable, CaseIterable {
    case startPreparedPause
}

/// The coarse, on-device context assembled for one signal — the ONLY payload sent
/// to Claude. No coordinates, no precise timestamps, no free-text history; only
/// the user's own place label and bucketed counts. Every field is checkable by
/// the deterministic engine so Claude can't cite evidence that doesn't exist.
public struct RiskContext: Equatable, Sendable, Codable {
    public let signal: RiskSignal
    /// The user's OWN label for the place — user-confirmed, never inferred.
    public let placeLabel: String
    /// A categorical descriptor for THIS moment (e.g. "mentalExhaustion",
    /// "socialPressure") derived on-device from the person's own recent tags — the
    /// key Claude compares against prior episode clusters. Never free text; "" when
    /// unknown. Same privacy class as `placeLabel` (user-sourced categories only).
    public let todayDescriptor: String
    /// Coarse local time: hour 0–23 and weekday 1–7 (Gregorian). No exact instants.
    public let localHour: Int
    public let weekday: Int
    /// How many prior cravings the engine has associated with this context.
    public let priorCravingsInContext: Int
    /// Whether a prepared plan exists, and (if so) its delay length in minutes.
    public let preparation: PreparationStatus
    public let preparedDelayMinutes: Int?
    /// Coarse recent-outcome summary in this context (resisted vs lapsed).
    public let recentResisted: Int
    public let recentLapsed: Int
    /// Device clock when the signal fired — used ONLY for freshness gating on
    /// device; not surfaced to Claude as a precise time.
    public let firedAt: Date
    /// Stable IDs the engine can back with real data, so a proposal's
    /// `supportingEvidenceIDs` must be a subset of these to be accepted.
    public let evidenceIDs: [String]

    public init(signal: RiskSignal, placeLabel: String, localHour: Int, weekday: Int,
                priorCravingsInContext: Int, preparation: PreparationStatus,
                preparedDelayMinutes: Int?, recentResisted: Int, recentLapsed: Int,
                firedAt: Date, evidenceIDs: [String], todayDescriptor: String = "") {
        self.signal = signal
        self.placeLabel = placeLabel
        self.todayDescriptor = todayDescriptor
        self.localHour = localHour
        self.weekday = weekday
        self.priorCravingsInContext = priorCravingsInContext
        self.preparation = preparation
        self.preparedDelayMinutes = preparedDelayMinutes
        self.recentResisted = recentResisted
        self.recentLapsed = recentLapsed
        self.firedAt = firedAt
        self.evidenceIDs = evidenceIDs
    }
}

/// One prior episode, reduced to categorical descriptors — the unit of evidence
/// Claude reasons across. No raw text, no coordinates, no precise time: only the
/// user's own tag category, the recorded outcome, and coarse time buckets. Its
/// `id` is what a proposal must cite (grounding), and it appears in the context's
/// `evidenceIDs`, so Claude can never reference an episode the engine didn't send.
public struct AgentEvidenceItem: Equatable, Sendable, Codable, Identifiable {
    public let id: String
    /// Categorical tag ("mentalExhaustion", "socialPressure", …) — user-sourced.
    public let descriptor: String
    /// The recorded outcome ("resisted" | "lapsed").
    public let outcome: String
    /// Coarse time bucket ("lateAfternoon", "evening", …).
    public let hourBucket: String
    /// "weekday" | "weekend".
    public let weekdayKind: String

    public init(id: String, descriptor: String, outcome: String,
                hourBucket: String, weekdayKind: String) {
        self.id = id
        self.descriptor = descriptor
        self.outcome = outcome
        self.hourBucket = hourBucket
        self.weekdayKind = weekdayKind
    }
}
