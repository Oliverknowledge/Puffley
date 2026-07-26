# Phase: Evidence-Grounded Claude Preparation Planner — API Contract (frozen)

Additive to the Recovery Engine phase. **Claude is a narrator and planner over verified user data —
never a predictor, clinician, or oracle.** The deterministic `RecoveryEngine` remains the single source
of truth for every number. Claude may only explain and organise facts the app supplies, and may only
select actions from an app-defined allowlist. Defining message: **"AI that never claims more than your
data can show."**

Nothing Claude returns starts an intervention, schedules a notification, or changes the taper. Every
such effect stays behind the same explicit consent the Recovery phase already enforces.

---

## 0. Architecture (feasibility-grounded)

```
iOS app  ──PreparationEvidencePacket (JSON)──►  Puffley proxy (server, holds the key)
         ◄──validated ClaudePreparationResponse──  ├─ builds the trusted, versioned system prompt
                                                    ├─ calls the Anthropic Messages API
                                                    └─ validates Claude's JSON, fails closed
```

- **No Anthropic key in the app, bundle, source control, or UserDefaults.** The app calls only the
  narrow Puffley endpoint. The key lives in the server's `ANTHROPIC_API_KEY` env var.
- **Transport:** app → proxy over `http://localhost:<port>` in dev (app ATS exception:
  `NSAllowsLocalNetworking`), HTTPS in any real deployment (documented). Base URL is configurable.
- **Offline fixture:** a deterministic canned `ClaudePreparationResponse` guarantees the full demo
  works with no network/API. In an explicit demo/fixture mode the result carries a subtle "example"
  marker; the normal judge flow shows no technical labels.
- **Enhancement, not dependency:** any failure falls back to the existing deterministic preparation
  offer. Manual delay + notification preparation are never blocked.

---

## 1. Request DTO — `PreparationEvidencePacket` (app → proxy)

Only summarised, already-derived facts. **No raw SwiftData models, no individual timestamps, no names,
no unrelated health data.**

```swift
public struct PreparationEvidencePacket: Codable, Equatable, Sendable {
    public let schemaVersion: Int              // == ClaudeSchema.request (1)
    public let timeWindowLabel: String         // "4–6 PM"
    public let startHourLocal: Int             // 0...23
    public let endHourLocal: Int               // 1...24
    public let totalRiskEvents: Int            // |E| across the whole observation window
    public let topBucketCount: Int             // events in the risk window (c1)
    public let runnerUpBucketCount: Int        // c2
    public let observationDays: Int            // span
    public let distinctTopBucketDays: Int      // distinct days contributing to the window
    public let confidence: EvidenceConfidence  // .tentative | .established  (never .insufficient — see §9)
    public let loggingConsistency: LoggingConsistencyLabel  // .stable | .unstable | .unknown
    public let currentDelayOptionsMinutes: [Int]           // [2,5,10,15]
    public let selectedDefaultDelayMinutes: Int            // one of the above
    public let allowedReplacementActions: [AllowedAction]  // id + label allowlist
    public let allowedEnvironmentalActions: [AllowedAction]
    public let preparednessComparison: PreparednessFacts?  // only when valid AND logging stable
}

public struct AllowedAction: Codable, Equatable, Sendable { public let id: String; public let label: String }
public enum EvidenceConfidence: String, Codable, Sendable { case tentative, established }
public enum LoggingConsistencyLabel: String, Codable, Sendable { case stable, unstable, unknown }
public struct PreparednessFacts: Codable, Equatable, Sendable {
    public let preparedResisted: Int; public let preparedTotal: Int
    public let unpreparedResisted: Int; public let unpreparedTotal: Int
}
```

Built by `PreparationEvidenceBuilder.packet(from: RecoveryInsight, preferences:…)` — a pure mapping
from the frozen `RecoveryInsight` (Recovery phase) plus the delay presets and the app's action
allowlists. It refuses to build (returns `nil`) unless `insight.riskWindow != nil` and
`confidence != .insufficient`.

---

## 2. Response DTO — `ClaudePreparationResponse` (proxy → app, strict JSON)

```swift
public struct ClaudePreparationResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int                       // == ClaudeSchema.response (1)
    public let patternSummary: String                   // ≤ 400 chars, 2–3 sentences
    public let planSummary: String                      // ≤ 500 chars
    public let suggestedPreparationOffsetMinutes: Int    // 0...120
    public let suggestedDelayMinutes: Int                // MUST ∈ currentDelayOptionsMinutes
    public let replacementActionID: String               // MUST ∈ allowedReplacementActions ids
    public let environmentalActionID: String?            // nil OR ∈ allowedEnvironmentalActions ids
    public let copingStatement: String                   // ≤ 160 chars
    public let evidenceReferences: [EvidenceReference]    // non-empty; each field ∈ known keys
    public let limitations: [String]                     // ≤ 4 items, each ≤ 200 chars
}

public struct EvidenceReference: Codable, Equatable, Sendable {
    public let field: EvidenceField    // which packet fact backs a statement
    public let claim: String           // ≤ 200 chars, the statement it supports
}
public enum EvidenceField: String, Codable, Sendable {
    case timeWindow, totalRiskEvents, topBucketCount, runnerUpBucketCount,
         observationDays, distinctTopBucketDays, confidence, loggingConsistency, preparednessComparison
}
```

---

## 3. Response validation (`ClaudeResponseValidator`) — fail closed

Applied **both** server-side and in the app (defence in depth). ANY failure ⇒ discard the response and
use the deterministic fallback (§8); never partially trust.

1. `schemaVersion == ClaudeSchema.response`.
2. `suggestedDelayMinutes ∈ packet.currentDelayOptionsMinutes`.
3. `0 ≤ suggestedPreparationOffsetMinutes ≤ 120`.
4. `replacementActionID ∈ allowed replacement ids`; `environmentalActionID` nil or ∈ allowed env ids.
5. `evidenceReferences` non-empty; every `field` is a known `EvidenceField`.
6. **If `packet.preparednessComparison == nil`, no `EvidenceReference.field == .preparednessComparison`
   is permitted** (Claude may not cite a comparison the app didn't supply).
7. Length caps: patternSummary ≤ 400, planSummary ≤ 500, copingStatement ≤ 160, each claim ≤ 200,
   limitations ≤ 4 × 200. Over-length ⇒ reject.
8. **Prohibited-language scan** (§5) over patternSummary, planSummary, copingStatement, every claim,
   and every limitation.
9. No control characters / no injected markup; strings are plain text only.
10. Executable values (`suggestedDelayMinutes`, action ids, offset) are taken **only** from validated
    fields — never parsed out of free-form prose.

---

## 4. Allowlisted actions (app-defined, `ClaudeActionCatalog`)

Replacement (`replacementActionID`): `cold-drink` "Have a cold drink" · `short-walk` "Take a short
walk" · `deep-breaths` "Take five slow breaths" · `brush-teeth` "Brush your teeth" · `chew-gum` "Chew
some gum" · `hands-busy` "Keep your hands busy".

Environmental (`environmentalActionID`, optional): `move-vape` "Put your vape somewhere less immediate"
· `change-room` "Move to a different room" · `step-outside` "Step outside for a moment".

All are generic, non-clinical, non-prescriptive coping actions. Unknown ids are rejected (§3.4).

---

## 5. Prohibited-language scan (`ProhibitedLanguage`)

Case-insensitive substring denylist across these categories; any hit rejects the response:
- **Predictive:** "you will crave", "you'll crave", "will relapse", "you are going to", "predicts",
  "forecast".
- **Causal (effectiveness):** "this causes", "because of preparing", "preparing reduces", "preparing
  works", "prevents", "will stop you", "leads to".
- **Diagnostic/medical:** "addiction", "addicted", "withdrawal", "diagnos", "disorder", "treatment",
  "cure", "symptom", "dose".
- **Shame/absolutism:** "you failed", "you must quit", "never vape again", "give up completely",
  "relapse" (as a verdict), "clean" (as abstinence status).

The same scan guards Recovery copy — this extends it. A pure-Swift function returning the matched term,
so tests can prove any hostile string fails.

---

## 6. System prompt (server-side, versioned — `server/systemPrompt.js`)

Trusted prompt is built on the server, never sent by the app. It instructs Claude to: use only supplied
evidence; distinguish observation from inference; never predict, never claim cause/effectiveness, never
diagnose or give medical/treatment advice; avoid shame/punishment/abstinence-absolutism; keep language
short and calm; attach `evidenceReferences` to factual statements; select actions only from the
provided allowlist; return strict JSON only (no prose outside JSON); acknowledge uncertainty when
`confidence == .tentative`; and omit any preparedness comparison when it is absent or logging is
unstable. Includes labelled **prohibited vs corrected** examples. Carries `promptVersion`.

---

## 7. Consent & privacy (`ClaudePreferences`)

- Claude features **off until consented** (`claudeEnabled` default `false`). Merely viewing the Recovery
  card sends nothing.
- First "Prepare with Claude" tap → a concise disclosure sheet: which summarised facts are sent; that
  raw history / exact timestamps are **not** sent; that the on-device engine found the pattern and
  Claude only words it and drafts a plan; that nothing activates without approval. Explicit accept
  required; declining sends nothing.
- Persisted preference; a Settings control disables Claude features and deletes any cached generated
  plan.

---

## 8. Failure & offline behaviour

Handle: no network, timeout, malformed JSON, API error, schema mismatch, unknown action id, model
refusal, over-length output, stale Recovery evidence, and the user leaving mid-request (stale-response
suppression). On any of these, fall back to the deterministic preparation offer with calm copy —
*"Puffley couldn't build the personalised explanation right now. You can still prepare a 5-minute delay
for your usual window."* Manual delay/notification preparation are never blocked.

---

## 9. UX (no chat transcript — a focused planner with one result)

- **Entry:** a "Prepare with Claude" action on the Recovery card, shown **only** when a qualifying risk
  window exists. Insufficient evidence keeps the deterministic "still learning" state — no manufactured
  AI insight.
- **Loading:** calm, e.g. *"Building a plan from your logged patterns…"* — no medical/prediction/
  diagnosis wording.
- **Result — three sections:** (1) *What Puffley noticed* (2–3 sentences, adapts to the data);
  (2) *Your preparation plan* (offset, an existing delay preset, one replacement action, one optional
  environmental action, one coping statement — all editable); (3) *Why this was suggested* (the exact
  deterministic evidence, with **"This is an observation, not proof that preparation caused the
  difference."** near any preparedness figures — never a causal before/after).
- **Controls:** edit, regenerate once (same packet unless data changed), save plan, prepare reminder
  (routes through the existing consented pre-arm), start delay manually, view evidence, dismiss without
  saving.
- Reuse the design system, typography, spacing, motion, and non-punitive palette. Result understandable
  in ~10 seconds. Accessibility XXL, Reduce Motion, VoiceOver, no overflow.

---

## 10. Seed-data correction

Make the Recovery evidence copy unambiguous and the seed numbers believable:
- Copy: *"Based on N logged events across D days"* (total) **and** separately *"The 4–6 PM window had X
  events across Y days"* — the window count must never read as the total unless equal.
- Retune the demo seed so the window count is believable (order of tens, not hundreds). Every displayed
  seed number stays derivable from the seeded records; tests assert the exact claims.

---

## 11. Demo flow (deterministic, ~3 min)

Above-target without red/shame → log a craving, calmly supported → Recovery names 4–6 PM and exposes its
evidence → **Prepare with Claude** → Claude explains the pattern and drafts a plan (the visual/narrative
peak) → user edits/accepts → explicit consent to schedule the reminder → app reiterates the delay never
starts automatically.

---

## 12. Ownership map (non-overlapping)

| Path | Owner |
|---|---|
| DTOs, `ClaudeSchema`, `ClaudeActionCatalog`, `EvidenceField`, `ProhibitedLanguage`, `ClaudeResponseValidator`, `PreparationEvidenceBuilder`, `ClaudePlannerClient` protocol + `FixtureClaudePlannerClient`, `ClaudePreferences` + in-memory, offline fixture, domain tests | **Agent A** |
| `Views/PrepareWithClaude*` (entry button, disclosure sheet, loading, 3-section result, edit/regenerate/save controls), `ClaudePlannerState`, preview factories | **Agent B** |
| `server/**` (proxy + system prompt), `HTTPClaudePlannerClient`, app ATS Info.plist + `.pbxproj`, consent persistence wiring, RecoveryCard/RootRouter integration, seed + Recovery-copy correction, demo route | **Orchestrator** |
| Adversarial hostile-response tests | **Agent C** |

Agents code against the committed compiling skeleton (frozen DTOs + protocols + stubbed client/validator).

---

## 13. Acceptance criteria

Real Claude path works through the secure server; **no key in app/repo**; request carries only minimal
summarised evidence; output is strict structured data; every executable value validated against
allowlists; every generated factual statement links to supplied evidence; no prediction/diagnosis/causal
claim is ever displayed; user explicitly approves the plan; notification consent stays separate;
deterministic fallback always works; seed claims are mathematically accurate; Debug + Release build; full
test suite passes; seeded judge flow verified at standard and accessibility text sizes. **Do not merge to
main without explicit instruction.**
