import Foundation

/// The Recovery Passport's read model — the patient's portable recovery identity
/// as ONE plain value type, understandable in under 30 seconds.
///
/// **What this is not.** It is not a dashboard, a report, or an export. A Wallet
/// boarding pass carries about three facts, so this carries **one headline and at
/// most three facts**; everything longer lives in `PassportFact.expanded` and is
/// only ever read behind progressive disclosure.
///
/// **Standalone by construction.** Nothing in this type refers to a clinician, a
/// clinic, a review, or a share destination. There is no field that reads as absent when
/// nobody else is attached: the pass's authority is `attribution` — the person's own
/// logs. A clinician system can later *read* this snapshot; it can never *complete*
/// it.
///
/// **Every number is counted, never inferred.** The engine owns the numbers; this
/// type only carries the ones it was handed. There is deliberately no percentage,
/// confidence score, or trend field anywhere below — see `PassportBuilder` for the
/// derivation rules and `PassportCopy` for the (non-causal) wording.

/// Which axis of the person's recovery a fact speaks to. The three primary kinds are
/// deliberately *orthogonal* — level, action, self-knowledge — so three facts say
/// three different things rather than three flavours of one.
public enum PassportFactKind: String, Equatable, Sendable, CaseIterable {
    /// How much, in puffs a day. The consumption reality.
    case dailyLevel
    /// The move this person actually reaches for, and how it has gone.
    case whatYouLeanOn
    /// The context where cravings have been hardest.
    case hardestMoment
    /// Raw craving counts. The early-days stand-in for `whatYouLeanOn` /
    /// `hardestMoment`, which need enough evidence to exist at all.
    case cravingsRecorded
    /// What a clinician agreed with this person, and when they next meet.
    ///
    /// The one fact on the pass that is not counted from the person's own logs — it is
    /// quoted from a plan. Its attribution line says so, because a number a clinician
    /// stated and a number Puffley counted are different kinds of claim.
    case clinicianPlan

    /// The leading SF Symbol for this fact. Quiet, non-clinical, never a chart glyph.
    ///
    /// `hardestMoment` deliberately uses `wind` rather than a cloud: the cloud is
    /// spoken for by `ProvenanceLevel.claudeReading`, and reusing it here would make
    /// a recorded fact wear the mark the app uses for "Puffley thinks". `wind` stays
    /// inside the weather identity — rougher conditions, not an alarm.
    public var glyph: String {
        switch self {
        case .dailyLevel:       return "number"
        case .whatYouLeanOn:    return "hand.raised"
        case .hardestMoment:    return "wind"
        case .cravingsRecorded: return "clock.arrow.circlepath"
        // A named human, not a sensor and not a model. Matches the mark the craving
        // flow's endorsement note already uses for clinician provenance.
        case .clinicianPlan:    return "person.crop.circle.badge.checkmark"
        }
    }
}

/// One fact on the pass. `label` + `value` are the glanceable pair (Wallet's
/// "GATE / A12"); `detail` is the one short line the face can afford; `expanded` is
/// the full, hedged sentence shown only in the disclosure sheet.
///
/// The unit lives in the **label**, not the value, so the number stays large and
/// scannable while the unit stays unambiguous ("Puffs a day" / "About 12").
public struct PassportFact: Identifiable, Equatable, Sendable {
    public let kind: PassportFactKind
    public let label: String
    public let value: String
    /// At most one short line under the value. `nil` when there is nothing honest
    /// to add — never a placeholder.
    public let detail: String?
    /// The full observational sentence, for the disclosure sheet.
    public let expanded: String

    public var id: String { kind.rawValue }

    public init(kind: PassportFactKind, label: String, value: String,
                detail: String?, expanded: String) {
        self.kind = kind
        self.label = label
        self.value = value
        self.detail = detail
        self.expanded = expanded
    }
}

public struct PassportSnapshot: Equatable, Sendable {
    /// Where this person is right now, in one plain sentence. **Position, never
    /// performance** — true on day 1 and day 300, so it never needs a caveat.
    public let headline: String

    /// 0…`PassportBuilder.maxFacts` facts, in the builder's priority order. A fact
    /// is present only when its data exists, so a short pass is an honest pass and
    /// never a skeleton of absent rows.
    public let facts: [PassportFact]

    /// The pass's own authority line — what makes it complete with nobody attached.
    public let attribution: String

    /// The ONE dignified sentence shown in place of the facts when there are none.
    /// Non-nil **iff** `facts.isEmpty`, so the empty state can never be a stack of
    /// per-section "no data" messages.
    public let emptyBody: String?

    /// An optional Claude reading of the person's own records. Disclosure-only and
    /// rendered at `.claudeReading` weight — a reading must never sit on the face
    /// beside recorded facts, where the eye would rank the two as equals.
    public let reading: String?

    /// Plain-language "how these were counted", for the disclosure sheet.
    public let method: String

    public var isEmpty: Bool { facts.isEmpty }

    public init(headline: String, facts: [PassportFact], attribution: String,
                emptyBody: String?, reading: String?, method: String) {
        self.headline = headline
        self.facts = facts
        self.attribution = attribution
        self.emptyBody = emptyBody
        self.reading = reading
        self.method = method
    }
}
