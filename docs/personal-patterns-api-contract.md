# Phase: Personal Patterns — API Contract (frozen)

Adds a **Personal Patterns** layer that answers one question: *"What has tended to help
me during different kinds of vaping cravings?"* — strictly **observational**, never causal.
The deterministic `PersonalPatternsEngine` owns every number, threshold, and eligibility
decision; Claude only (a) turns messy words into structured context (existing Craving
Understanding layer) and (b) narrates Engine-**approved** findings into one short synthesis.

The product is unchanged: Puffley helps people reduce vaping by helping them through
cravings. The in-moment craving support remains the **day-one value**; patterns appear as
records accumulate. Nothing existing is removed.

## 0. Frozen decisions

- **P1 — Engine owns truth.** All rates, tiers, counts, comparisons, and "which finding may
  be shown" are computed by `PersonalPatternsEngine` (pure, deterministic, unit-tested).
  Claude never calculates, selects, ranks, or changes confidence.
- **P2 — Observational only.** Copy uses "was followed by" / "has been followed by" /
  "your records suggest" / "there is not enough information yet." NEVER "works", "caused",
  "proved", "best", "definitely", or any statistical-significance claim.
- **P3 — Raw words stay ephemeral.** Only structured `triggerCategory` + provenance persist
  (already true). This phase persists NO new free text.
- **P4 — Cold-start is honest.** Below thresholds → a learning state that shows *progress
  toward* an observation ("2 more recorded moments before an early observation about
  after-work cravings"), never a fabricated insight, never pressure to manufacture entries.
- **P5 — Plans-honoured is separate from outcome.** Following a prepared action and the
  terminal craving outcome are two independent truths; a user may honour the plan and still
  vape, recorded without shame.
- **P6 — Recommendations get smarter, never pushier.** A supported finding may *inform* the
  wording of a recommendation ("in similar recorded moments, a 5-minute pause has often been
  followed by the craving passing"); thin data → the existing generic default. Alternatives
  are never withheld.

---

## 1. Data model — existing vs. new (proven by inspection)

### Already stored on `Craving` (reuse; do NOT re-add)
| Need | Field |
|---|---|
| timestamp / time window | `timestamp` (+ calendar bucketing, reuse `RecoveryEngine`) |
| distinct day | `startedAt` → `calendar.startOfDay` |
| structured context/trigger | `triggerCategory: CravingTrigger?` |
| trigger source (provenance) | `triggerSource: TriggerSource` |
| intervention recommended | `recommendedKind: InterventionKind?` |
| intervention used | `usedKind: InterventionKind?` |
| whether prepared | `wasPrepared: Bool` |
| terminal outcome | `outcome: CravingOutcome?` (`resisted` / `gaveIn`) |
| delay duration | `delayMinutes` / `usedKind` |
| escalated | `didEscalate` |

### New fields (ONLY these — all additive, defaulted, CloudKit-safe)
1. **`Craving.planFollowThrough: PlanFollowThrough`** — user-reported when the moment was
   prepared. `enum PlanFollowThrough: String, Codable { case followed, partial, notFollowed, notApplicable }`;
   default `.notApplicable`. Round-tripped via `rawValue` in `SwiftDataCravingStore`.
2. **`Preparation.preparedActionCode: String?`** — the `InterventionKind.code` the user
   committed to for the window (e.g. `"delay:5"`, `"tiny:walk"`). Default `nil` ⇒ the delay of
   `durationMinutes` (backward-compatible). Round-tripped in `SwiftDataPreparationStore`.

No other fields. No raw text.

---

## 2. Prepared-action semantics (P5)

- A **prepared action** is a chosen *support* action for a window (delay / hold / a Tiny
  Action) — NEVER a commitment to "not vape."
- `planFollowThrough` records whether the user did what they planned: `followed` (did the
  planned action), `partial` (started but changed/curtailed), `notFollowed` (didn't), or
  `notApplicable` (the moment wasn't prepared). Captured in the flow; never inferred as a
  substitute for outcome.
- **Both truths shown when relevant:** "You followed your five-minute pause plan, then still
  vaped. The follow-through is recorded separately from the outcome."

---

## 3. `PersonalPatternsEngine` (Agent A; pure, deterministic)

```swift
public static func report(cravings: [Craving], now: Date,
                          calendar: Calendar = .current,
                          config: PersonalPatternsConfig = .default) -> PersonalPatternsReport
```

Context key = the `triggerCategory` when present, else the time-of-day window bucket (reuse
`RecoveryEngine` bucketing). Only **resolved** cravings (`outcome != nil`) count toward
rates; unresolved/dismissed are excluded.

### Finding model
```swift
public struct PersonalPatternFinding: Identifiable, Equatable, Sendable {
    public let id: String                 // stable: "\(kind)|\(contextKey)|\(interventionCode?)"
    public let kind: FindingKind          // .contextIntervention | .hardestContext | .preparedComparison | .planFollowThrough
    public let contextLabel: String       // "after-work", "social", … (deterministic copy)
    public let interventionLabel: String? // "a five-minute pause", "stepping away", …
    public let passedCount: Int
    public let totalCount: Int
    public let distinctDays: Int
    public let observationStart: Date
    public let observationEnd: Date
    public let confidence: PatternConfidence   // .none(suppressed) | .early | .moderate
    public let comparison: PatternComparison?  // two arms, both ≥ min samples, else nil
    public let limitationReason: LimitationReason?  // set when suppressed / cold-start
}

public struct PersonalPatternsReport: Equatable, Sendable {
    public let findings: [PersonalPatternFinding]        // supported, ranked by coverage then recency
    public let learning: [LearningState]                 // per-context cold-start progress (P4)
    public let plansHonoured: PlansHonouredSummary?      // §5
    public let observationStart: Date?
    public let observationEnd: Date?
    public let distinctDays: Int
    public let lastUpdated: Date
}
```

`PatternConfidence`: `.none` (suppressed), `.early`, `.moderate`. Rate is `passedCount /
totalCount` but is **never** shown as a bare percentage where n is small — always
"X of Y recorded moments".

---

## 4. Confidence & anti-overclaiming thresholds (`PersonalPatternsConfig`; frozen defaults)

Documented BEFORE UI. All configurable; conservative.

| Knob | Default | Meaning |
|---|---|---|
| `minAttemptsEarly` | 3 | < 3 → no claim (`.none`, cold-start) |
| `minAttemptsModerate` | 6 | ≥ 6 (with day spread) → `.moderate` |
| `minDistinctDaysEarly` | 2 | early observation needs ≥ 2 distinct days |
| `minDistinctDaysModerate` | 3 | moderate needs ≥ 3 distinct days |
| `minComparisonSamplesPerArm` | 3 | a comparison shows only if BOTH arms ≥ this |
| `recencyWindowDays` | 14 | "harder lately" is computed within this window |
| `minRecencyAttempts` | 4 | "harder lately" needs ≥ this in-window |
| `tieMargin` | 0.15 | pass-rate arms within this are "similar", never ranked "better" |
| `consistencyFloorDays` | (reuse `RecoveryConfig` logging-consistency guard) | unstable logging → suppress comparisons |

Rules:
- **< `minAttemptsEarly`** attempts for a context/pair → suppressed; emit a `LearningState`
  with `attemptsNeeded = minAttemptsEarly − n`.
- **Comparisons** (prepared vs unprepared; intervention A vs B) require BOTH arms ≥
  `minComparisonSamplesPerArm` AND stable logging; else no comparison, and never a "better".
- **Ties / overlaps** within `tieMargin` → present side-by-side, never ranked.
- **Selection bias acknowledged:** because interventions were *recommended* (not randomised),
  the "How was this calculated?" sheet states this in plain language; the engine never treats
  it as causal.
- **No fabricated significance.** No p-values, no "statistically significant."

---

## 5. Plans honoured (secondary; P5)

```swift
public struct PlansHonouredSummary: Equatable, Sendable {
    public let followed: Int          // planFollowThrough == .followed
    public let partial: Int
    public let preparedTotal: Int      // moments that had a prepared action
    public let windowLabel: String     // "this week", from the recency window
}
```
Copy: "You followed your prepared action in 8 of 10 recorded difficult moments this week."
NOT a streak, NOT a worth-score, NEVER shown in a way that hides the vaping outcome.

---

## 6. Deterministic copy (`PersonalPatternsCopy`; Agent A; denylist-safe)

Produces every user-facing string: context labels, finding sentences (observational),
confidence/coverage phrases ("Early observation · 5 moments across 4 days"), cold-start
lines, the plans-honoured line, and the "How was this calculated?" body. Scanned by the
recovery denylist + a phase-specific causal denylist (`works`, `caused`, `proved`, `best`,
`definitely`, `because of`, `guarantee`). A fuzz test asserts no finding across a matrix is
causal or fabricated.

---

## 7. Claude longitudinal synthesis (orchestrator; fail-closed)

`POST /v1/patterns`. The Engine sends ONLY **approved** findings + exact counts + tiers.
```swift
public struct PatternsSynthesisRequest: Codable {   // schemaVersion 1
    let findings: [ApprovedFindingFacts]   // {contextLabel, interventionLabel?, passed, total, distinctDays, tier}
    let plansHonoured: PlansHonouredFacts?
    let hardestContextLabel: String?
}
public struct PatternsSynthesisResponse: Codable {  // schemaVersion 1
    let overview: String                   // ≤ 320 chars, ONE short paragraph
    let referencedFindingIDs: [String]     // ≥1; each must map to an approved finding
}
```
- Claude produces ONE overview; every numerical/behavioural claim must trace to an approved
  finding (facts-only). `PatternsSynthesisValidator` rejects: schema drift, over-length,
  empty/again unknown references, causal denylist, diagnosis, any number not present in the
  supplied facts. Any failure → **deterministic overview** built from the same findings by
  `PersonalPatternsCopy.overview(_:)`. Consent-gated + on-device fallback, same as
  `/v1/understand`.
- Claude NEVER: calculates, selects findings, changes confidence, invents a statistic, claims
  causality, diagnoses, or persists words.

---

## 8. UI (Agent B) — "Your patterns" / "What Puffley has noticed"

One focused screen (not a chart dashboard): the Claude/deterministic **overview** at top,
then a small number of **finding cards** (context heading · observational sentence · a
coverage chip "Early/Moderate observation · N moments across D days" · a quiet "How was this
calculated?" affordance · an observational disclaimer), a **learning/cold-start** card, and a
secondary **plans-honoured** line. Reuses the design system; no causal wording, no praise, no
fabricated insight. Accessibility: XXL Dynamic Type, Reduce Motion, VoiceOver; no horizontal
overflow. Entry point from Progress (demoted charts) / Today.

---

## 9. Ownership map (non-overlapping)

| Concern | Owner |
|---|---|
| `PersonalPatternsEngine`, aggregation, confidence/coverage rules, prepared-action + plans-honoured metrics, `PersonalPatternsCopy`, `PersonalPatternsConfig`, domain tests | **Agent A** |
| "Your patterns" screen, finding cards, cold-start states, "How calculated?" sheet, prepared-action follow-through UI (capture + display), accessibility/visual tests | **Agent B** |
| `Craving.planFollowThrough` + `Preparation.preparedActionCode` fields + store mapping + migration, routing, `/v1/patterns` prompt+server+client+validator, demo persona extension, integration | **Orchestrator** |
| Adversarial: sparse/inconsistent logging, misleading-comparison prevention, exact threshold boundaries, timezone/calendar, XXL, Reduce Motion, Debug/Release, full sim walkthrough | **Agent C** |

Agents build against the committed compiling skeleton.

## 10. Testing (no coverage reduction)
Deterministic: aggregation correctness; threshold boundaries (2/3/5/6 attempts, distinct-day
gates); comparison both-arms rule; tie handling; suppression + cold-start progress; recency
window; plans-honoured separation from outcome; copy observational + denylist-safe + no
fabrication; `/v1/patterns` validator fail-closed + facts-only + no invented number; persistence
round-trip of the two new fields; raw-text non-persistence. Demo fixture: seeded records
mathematically produce the stated findings (no hardcoded UI). Regression: full existing suite.
UI: overflow / XXL / Reduce Motion / VoiceOver; crisis + understanding unaffected.

## 11. Completion criteria
Every finding traces to real records; no causal language; sparse data honest; cold-start keeps
day-one craving value; raw words ephemeral; Claude cannot invent/calculate; plans-honoured
separate from outcome; existing features + tests green; seeded findings mathematically verified;
Debug + Release build; Personal Patterns flow visually inspected on Simulator.
