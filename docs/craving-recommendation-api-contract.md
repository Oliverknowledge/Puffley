# Phase: Craving Recommendation & Capped Escalation — API Contract (frozen)

Evolves the craving flow from *pick-a-delay → run → 2-outcome* to *recommend one →
run → 3-outcome → capped escalation → compassionate close*, **preserving** the delay
engine, persistence, taper, Recovery Engine insight, Claude planner, and design system.

Fully on-device for everything needed to survive a craving. Non-punitive throughout.

## 0. Frozen decisions (philosophy + the confirmed refinements)

- **C1 — Two language layers.** The Recovery Engine owns *facts* and never speaks. A
  **deterministic copy layer (`RecoveryCopy`) owns all IN-MOMENT language** (recommendation
  reason, escalation, close, after-lapse reframe) — instant, offline, denylist-scanned,
  incapable of fabrication. **Claude owns only BETWEEN-MOMENT language (the existing
  planner) and the explicit opt-in "Talk it through."**
- **C2/M2 — Claude is a composer, not a chat.** One invocation → **exactly one** composed
  response. No thread, no message input, no follow-up turn.
- **C3/M7 — Learning via additive `Craving` fields**, not a per-attempt store:
  `recommendedKind`, `usedKind`, `didEscalate`. `wasAccepted` is **derived**
  (`recommendedKind == usedKind`), never stored.
- **C4 — "Still craving" is a flow branch, not an outcome.** Terminal outcomes stay
  `resisted` / `gaveIn`; `CravingOutcome`, `CravingMetrics`, export are untouched.
- **C5/M3 — Accountability v1 = iOS Share Sheet** (`ShareLink`/`UIActivityViewController`)
  with a prefilled check-in. No Shortcuts, no backend.
- **M1 — Offline-complete.** Every step required to get through a craving works with no
  network. The opt-in "Talk it through" **falls back to a deterministic composed line**
  from the same Engine facts when offline or on any failure.
- **M4 — Evidence before adaptive.** The engine defaults to the safe primary move and makes
  **no personalised claim** until per-user evidence clears a threshold; below it the copy is
  generic-but-true.
- **M5 — Product invariant (tested):** every craving journey **terminates within three
  interactions after the first intervention begins.** No infinite ladder.
- **M6 — Claude speaks only from facts explicitly supplied** in its packet; the validator
  rejects any statement citing an unsupplied fact.

---

## 1. Interventions (Agent A domain)

```swift
public enum InterventionKind: Equatable, Sendable {
    case delay(minutes: Int)     // primary — the timed pause
    case hold                    // primary — the untimed "hold, it passes"
    case tinyAction(id: String)  // secondary — a thing to do with the space

    public var code: String { … }          // stable persistence code: "delay:5" | "hold" | "tiny:walk"
    public init?(code: String) { … }
}

public struct TinyAction: Identifiable, Equatable, Codable, Sendable {
    public let id: String; public let label: String; public let systemImage: String; public let isCustom: Bool
}
public enum TinyActionCatalog { public static let defaults: [TinyAction] }  // water, walk, stretch, gum, brush teeth
```

`TinyActionStore` (protocol + `InMemory`; orchestrator adds an app-group `UserDefaults`
impl): `all()`, `add(_)`, `remove(id:)`. User-created actions are `isCustom = true`.

---

## 2. Recovery Engine — the recommendation (Agent A; deterministic, evidence-gated)

```swift
public enum RecommendationConfidence: Equatable, Sendable { case defaulting, emerging, established }

public struct RecommendationEvidence: Equatable, Sendable {
    public let windowLabel: String?   // "4–6 PM" or nil when not in a known window
    public let usedCount: Int         // times this kind was used in this context
    public let passedCount: Int       // of those, how many were `.resisted`
}

public struct InterventionRecommendation: Equatable, Sendable {
    public let kind: InterventionKind
    public let confidence: RecommendationConfidence
    public let evidence: RecommendationEvidence
}

public static func recommendation(cravings: [Craving], tinyActions: [TinyAction],
                                  escalationStep: Int, now: Date,
                                  calendar: Calendar = .current,
                                  config: RecoveryConfig = .default) -> InterventionRecommendation
```

Rules (M4 evidence-before-adaptive):
- **`defaulting`** — below the evidence threshold (`< config.minRecommendationSamples`, default
  **5** used-in-context) → return the safe default: `.delay(minutes: 5)` (step 0) or a
  documented alternate (step 1). Copy makes **no** personalised claim.
- **`emerging`** — threshold met but not dominant → the best kind by pass-rate, deterministic
  tie-break (primary > secondary; then lower `code` lexicographically). Copy may say a soft,
  true thing ("a short delay is a good first move here").
- **`established`** — clear per-user winner (pass-rate margin over runner-up, ≥ `minSamples`
  each) → copy may make the personalised claim ("this has held for you here").
- On escalation (`escalationStep 1`), never re-recommend the just-failed kind; prefer a
  *different modality* (a Tiny Action after a cognitive pause). Pure; reads `Craving` only.

---

## 3. In-moment language — `RecommendationCopy` (Agent A; deterministic, gated, denylist-safe)

A **dedicated** enum (not the recovery-insight `RecoveryCopy`) so craving in-moment language
stays separate. Committed skeleton signatures:

```swift
static func title(_ r: InterventionRecommendation, tinyActions: [TinyAction]) -> String   // "Wait 5 minutes"
static func reason(_ r: InterventionRecommendation) -> String                   // gated by confidence (§2)
static func escalationTitle(_ r: InterventionRecommendation, tinyActions: [TinyAction]) -> String
static func closeLine(passed: Bool?, didEscalate: Bool) -> String               // compassionate; AVE-safe on a lapse
static func afterLapseReframe() -> String                                       // one AVE-interrupting line, no question
```

Never fabricates a number absent from the evidence; scanned by the recovery denylist
(no prediction/causal/medical/shame). `reason` returns generic copy unless
`confidence == .established`.

---

## 4. Craving flow state machine (Agent B) + the M5 invariant

`CravingState.Phase` becomes:
`.recommendation → .running → .outcome → (.escalation → .running → .outcome)* → .finalSupport → .closed`

**Invariant (M5):** counting from the first `.running`, the journey reaches `.closed` within
**≤ 3 interactions** (an *interaction* = an outcome choice or a final-support choice).
Concretely `escalationStep ∈ {0,1,2}`: step 0 (recommended) → step 1 (one alternate) →
step 2 (final support / close). `CravingState` enforces the cap; a test asserts no reachable
sequence exceeds it and that every path terminates in `.closed`.

- `.recommendation` — shows `RecoveryEngine.recommendation(step:0)` + "Other options".
- `.running` — the delay ring (delay/hold) or a light Tiny-Action runner. Reuses the
  existing `CountdownRing`/`DelayTimerView` for timed kinds.
- `.outcome` — three equal-weight, non-punitive: **It passed / Still craving / I vaped**
  (§5). Records the learning fields (§6).
- `.escalation` — `recommendation(step:1)`; one alternate; then `.running` → `.outcome`.
- `.finalSupport` — only after step-1 still-craving: the user chooses ❤️ Ask (Share Sheet) /
  🤖 Talk it through / Just close. Never auto-chosen. Then `.closed`.
- `.closed` — the compassionate close + transparent learning line + the between-sessions
  "prepare for tomorrow?" offer (routes to the existing planner).

---

## 5. Outcome (Agent B; C4)

Three buttons, identical weight, no red/orange, no glyph/mascot/shame:
- **It passed** → `record(.resisted)` → learn → `.closed`.
- **I vaped** → `record(.gaveIn)` → learn → `.closed` (with one `afterLapseReframe` line).
- **Still craving** → not an outcome; advances to `.escalation` (step ≤ 2) or, at the cap,
  to `.finalSupport`.

`CravingOutcome` is unchanged (still `resisted`/`gaveIn`).

---

## 6. `Craving` model (orchestrator; additive, CloudKit-safe — the `wasPrepared` pattern)

Adds, all defaulted: `recommendedKind: InterventionKind?`, `usedKind: InterventionKind?`,
`didEscalate: Bool = false`. `wasAccepted` is a **computed** property
(`recommendedKind == usedKind`), never stored. `SwiftDataCravingStore` maps the two kinds
via their `code` strings (like `outcomeRawValue`). Lightweight migration; existing rows read
back with `nil`/`false`; export/analytics unaffected.

---

## 7. Escalation & final support (Agent B + orchestrator)

- One alternate at step 1 (a different modality). One final rung at step 2.
- **Final rung is the user's choice** — ❤️ Ask (Share Sheet, §9) · 🤖 Talk it through (§8) ·
  Just close. The engine may *order/suggest* but never auto-selects a human vs. a model.
- After the final rung, **always** a compassionate close. No path loops back into a decision.

---

## 8. Claude "Talk it through" — the moment composer (orchestrator; M1, M2, M6)

Reuses the existing proxy + validator discipline. A minimal, moment-specific schema:

```swift
public struct ClaudeMomentPacket: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let timeWindowLabel: String?
    public let cravingElapsedSeconds: Int
    public let typicalCravingSeconds: Int?     // from the user's own history, or nil
    public let recentPassRate: PassRateFacts?  // prepared count / passed, this context
    public let confidence: RecommendationConfidence
}
public struct ClaudeMomentResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let line: String                    // ONE composed reflect/reframe line
    public let evidenceReferences: [EvidenceReference]   // reuse the planner's type; ≥1
}
```

- **Exactly one** response per invocation (M2). No user text input; no follow-up.
- **Facts-only** (M6): the validator rejects any `line` whose evidence reference cites a fact
  absent from the packet, plus the full prohibited-language scan and length caps — same
  fail-closed discipline as the planner.
- **Offline / any failure (M1):** fall back to a **deterministic composed line** built from
  the same packet by `ClaudeMomentFixture.response(for:)` (the offline composer, wrapped by
  `FixtureClaudeMomentClient`) — so "Talk it through" always returns something calm and true,
  with no network.
- A `/v1/moment` prompt is added to the server; `ClaudeMomentClient` (protocol) has a
  `Fixture` (offline/demo) and an `HTTP` conformance that re-validates in-app.

---

## 9. Accountability — Share Sheet v1 (orchestrator; C5/M3)

"❤️ Ask a friend" presents the system Share Sheet with a prefilled, non-punitive message
("Having a tough moment — just checking in."). The user picks Messages/WhatsApp/etc. Nothing
is sent by Puffley; no contacts, no backend, no chat surface. Composable offline (delivery is
the messaging app's job). Returns straight to the close.

---

## 10. Learning (orchestrator + Agent A) — transparent, never forceful

Recorded per craving (§6): recommended kind, used kind (⇒ accepted derived), escalated,
outcome, elapsed. `RecoveryEngine.recommendation` aggregates per-context per-kind pass rate
from these to rank moves (§2). **Guardrail:** learning may change *what* is recommended and
*whether* preparation is offered; it may **never** add rungs, nag, or escalate faster. A test
scans that no learning path increases pressure.

---

## 11. Migration impact
Additive `Craving`/`CravingModel` fields (defaulted, CloudKit-safe) → SwiftData lightweight
migration. New `TinyActionStore` (UserDefaults) → no migration. No breaking changes to any
store. `CravingOutcome` unchanged.

---

## 12. Ownership map (non-overlapping)
| Path | Owner |
|---|---|
| `InterventionKind`, `TinyAction(Catalog)`, `RecommendationEvidence`/`Confidence`/`InterventionRecommendation`, `RecoveryEngine.recommendation`, `RecoveryCopy` moment additions, `TinyActionStore` protocol+InMemory, domain tests | **Agent A** |
| `CravingState` rework + phases, the new craving views (recommendation / 3-outcome / escalation / final-support / close / Tiny-Action runner / Talk-it-through), preview factories | **Agent B** |
| `Craving`+`SwiftDataCravingStore` fields, `CravingActionService` updates, `TinyActionStore` (UserDefaults) + Settings, Share Sheet, `/v1/moment` server + `ClaudeMomentClient` + validator, routing/wiring, migration | **Orchestrator** |
| Adversarial (hostile moment responses) + UI validation | **Agent C** |

Agents code against the committed compiling skeleton.

## 13. Testing (no coverage reduction)
Deterministic: recommendation ranking / confidence gating / thin-data default / tie-break;
`RecoveryCopy` gating (no fabrication, denylist-safe, generic-until-established); the
`CravingState` machine incl. **the M5 ≤3-interaction invariant and always-terminates**;
learning-field recording + derivation of `wasAccepted`; `ClaudeMoment` validator fail-closed
+ facts-only + one-response; the offline `momentLine` fallback. Adversarial: hostile moment
payloads all fail closed. Regression: existing craving/delay tests, `CravingMetrics`, insight
green. UI: no overflow, XXL, Reduce Motion, VoiceOver, 3-outcome equal weight.

## 14. Rollout
Contract+skeleton → Engine+copy+tests (A) → flow rework (B) → orchestrator (migration, Tiny
Actions, Share Sheet, `/v1/moment`, wiring) → adversarial+validation (C) → Debug+Release +
full suite + on-sim walkthrough → **stop; no merge to `main` without instruction.**
