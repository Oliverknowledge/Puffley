# Craving Replay — API contract (FROZEN)

Status: **frozen** 2026-07-23. One added feature. Does not redesign the app, adds no
chatbot, adds no speculative AI. Builds on the existing fail-closed Claude architecture
(`craving-understanding`, `personal-patterns` contracts) and reuses its consent, proxy,
validators, denylist, crisis screener, and data-minimisation discipline verbatim.

Purpose: after a completed craving, help a committed quitter *see the sequence that led
there* and identify **one possible earlier intervention point** — non-punitively,
observationally, and only from data they actually provided or the app actually recorded.

---

## §0. Principles (P-R1 … P-R8)

- **P-R1 — Engine owns truth.** The Recovery Engine / `Craving` record is the sole source
  of timestamps, interventions, outcomes, preparation, and any future recommendation.
  Claude only *organises and cautiously interprets* supplied information.
- **P-R2 — Observational, never causal.** Copy may say "may have started building", "your
  records suggest", "the earliest recorded signal was", "one possible earlier intervention
  point is". It may NEVER say "this caused your craving", "we proved the trigger", "the
  craving started when…", or assert one event caused another.
- **P-R3 — No invention.** No event, timestamp, or fact the user never provided. Gaps stay
  gaps. Claude may not fill them as fact.
- **P-R4 — Provenance on every event.** Every timeline event carries a `source`
  (`appRecorded` / `userReported` / `claudeInterpretation`) and `supportingInputIDs`.
  Facts and interpretations are **visually distinct** and never blurred.
- **P-R5 — Useful even on "I vaped".** A lapse replay stays compassionate and useful; it
  never shames, never diagnoses, never turns into therapy.
- **P-R6 — Raw text ephemeral.** Raw words are used to generate a replay and then dropped.
  They are **never persisted**. (Consistent with understanding-layer U6.)
- **P-R7 — Honest about uncertainty.** Thin data → an explicit "not enough detail yet"
  state, never a fabricated narrative.
- **P-R8 — Crisis-safe.** The on-device crisis screener runs on raw text BEFORE any send.
  Crisis language suppresses replay entirely and routes to locale-aware resources.

---

## §1. Persistence decision (DECISION: on-demand, not persisted)

The brief invited a choice ("consider whether replay should be generated on demand rather
than permanently stored"). **Decision: replay is generated on demand and NOT persisted in
this phase.** Rationale:

1. Raw text is never persisted (P-R6/U6). A replay *saved* and re-opened later could not
   reconstruct the rich (thought/feeling) version anyway — only the structured skeleton,
   which is already recomputable from the `Craving` on demand. So persistence buys nothing
   the engine can't rebuild, at the cost of a new store + migration risk.
2. On-demand generation is the strongest reading of data-minimisation: raw words are
   *always* ephemeral because there is no save path that could capture them.
3. No new SwiftData store, no schema migration, no widget-target churn.

The structured replay types are nonetheless defined as `Codable` so a future **opt-in**
"Save replay" (structured events + provenance + `promptVersion`, never raw transcript) is a
drop-in addition. It is explicitly **out of scope** for this phase.

**No new field is added to `Craving` or any store.** Replay reads existing records only.

---

## §2. Existing data reused (no new persisted fields)

Replay is assembled from fields the app already records on `Craving`:

| Fact | Field | Provenance id |
|---|---|---|
| When | `timestamp` / `startedAt` | `timestamp` |
| Time window | derived (`RecommendationEvidence.windowLabel` / hour) | `timeWindow` |
| Situational context | `triggerCategory` (+ `triggerSource`) | `trigger` |
| Move used | `usedKind` | `interventionUsed` |
| Move recommended | `recommendedKind` | `interventionRecommended` |
| Prepared | `wasPrepared` | `wasPrepared` |
| Plan follow-through | `planFollowThrough` | `planFollowThrough` |
| Delay length | `delayMinutes` | `delay` |
| Outcome | `outcome` | `outcome` |
| The person's own words | **ephemeral** raw text (in-moment only) | `userText` |

`allowedInputIDs` (the closed provenance vocabulary): `timestamp`, `timeWindow`, `trigger`,
`interventionUsed`, `interventionRecommended`, `wasPrepared`, `planFollowThrough`, `delay`,
`outcome`, `userText`.

Raw text is available ONLY at in-moment generation (the just-typed "what's making this
harder?" words, held in memory by `CravingState`, never written to a store). Replays opened
later from a detail screen or Personal Patterns have no raw text → structured-only (thinner)
replay. This is honest, not a bug.

---

## §3. Replay domain model (FROZEN)

```
enum ReplayEventSource: String, Codable { appRecorded, userReported, claudeInterpretation }
enum ReplayEventKind:   String, Codable { context, thought, feeling, craving, intervention, outcome }
enum ReplayConfidence:  String, Codable { low, medium, high }

struct CravingReplayEvent: Identifiable, Equatable, Codable {
    let id: UUID
    let order: Int                     // 0-based position in the reconstructed sequence
    let source: ReplayEventSource
    let kind: ReplayEventKind
    let text: String
    let timestamp: Date?               // ONLY when actually known (app-recorded); else nil
    let confidence: ReplayConfidence
    let supportingInputIDs: [String]   // ⊆ allowedInputIDs; non-empty
}

struct ReplayEarlierPoint: Equatable, Codable {
    let label: String                  // e.g. "As work ends"
    let reason: String                 // cautious, observational
    // Handoff target: the existing Engine prepare route (§7). No new schedule invented here.
}

struct CravingReplay: Equatable {
    let events: [CravingReplayEvent]   // ordered by `order`
    let observation: String?           // "What Puffley noticed" — cautious, may be nil
    let earlierPoint: ReplayEarlierPoint?
    let isSufficient: Bool             // false → show the "not enough detail" state
    let source: TriggerSource          // .claude when Claude contributed lead-up events, else .onDevice
    let promptVersion: Int
}
```

**Division of labour (the safety-critical rule):**

- **The engine owns all `appRecorded` events** — intervention, outcome, and the known-time
  context — with real timestamps. Claude may NEVER emit an `appRecorded` event.
- **Claude owns only lead-up events** — `context` / `thought` / `feeling` derived from
  `userText` — tagged `userReported` (things they said happened) or `claudeInterpretation`
  (cautious reading), never with a timestamp, and the single **observation** +
  **suggestedEarlierPoint**.
- The engine **merges**: `[Claude lead-up events, in returned order]` → a neutral
  "A craving started." marker (`kind: craving`, `appRecorded`, no timestamp — its exact
  start is unknown by design) → `[appRecorded intervention]` → `[appRecorded outcome]`,
  renumbering `order`. On any Claude failure the lead-up events are simply absent.

---

## §4. Deterministic fallback (always available, offline)

`OnDeviceReplayBuilder.build(craving:now:calendar:)` produces a `CravingReplay` from
structured fields ONLY (no raw text, no thought/feeling):

1. **context** (if `triggerCategory != nil`): "You noted this was a {contextLabel} moment."
   `appRecorded`, prov `[trigger]`, no timestamp.
2. **craving** marker: "A craving started." `appRecorded`, prov `[timestamp]`, no timestamp
   on the event (start time is not precisely known — this is the whole point).
3. **intervention** (if `usedKind != nil`): "You started {interventionLabel}."
   `appRecorded`, timestamp = `startedAt`, prov `[interventionUsed, timestamp]`.
4. **outcome** (if `outcome != nil`): "You recorded that the craving passed." /
   "You recorded a vape." (non-shaming), `appRecorded`, timestamp = `endedAt`,
   prov `[outcome]`.

**Sufficiency:** `isSufficient == false` when the structured skeleton has fewer than **2**
substantive events (e.g. only an in-progress craving with no outcome and no context/used
kind) AND no raw text was available. Then `events == []`, `observation == nil`,
`earlierPoint == nil`, and the UI shows the honest empty state.

**Deterministic earlier point:** the earliest *supported* context.
- If a `context` event exists → `label` from the trigger ("As work approaches", "Around
  social moments", etc.), `reason` = "This was the earliest supported context in your
  records." 
- Else if only a time is known → `label` = "A little earlier", `reason` = "The earliest
  recorded signal was around {timeLabel}."
- Else → `earlierPoint == nil`.

The deterministic `observation` is cautious and optional: e.g. "The craving may have started
building before you opened Puffley." — only when a `context` event exists; otherwise nil.

---

## §5. Claude's role & `/v1/replay` (FROZEN)

Claude does exactly what deterministic code cannot: read messy words and extract a small,
ordered, provenance-tagged lead-up sequence. It never touches timestamps, interventions,
outcomes, preparation, or recommendations.

**Request** (only ephemeral text + approved app facts + allowed vocabularies; ≤ 8 KB):
```json
{
  "schemaVersion": 1,
  "userText": "just finished work, walked past the usual shop, thought one won't matter",
  "contextLabel": "work-related",
  "timeLabel": "around 5 PM",
  "interventionLabel": "a five-minute pause",
  "outcomeLabel": "the craving passed",
  "wasPrepared": false,
  "allowedEventKinds": ["context", "thought", "feeling"],
  "allowedSources": ["userReported", "claudeInterpretation"],
  "allowedInputIDs": ["userText"]
}
```

**Response** (lead-up events only; strict JSON):
```json
{
  "schemaVersion": 1,
  "events": [
    { "kind": "context", "source": "userReported", "text": "You said you'd just finished work.", "confidence": "high", "supportingInputIDs": ["userText"] },
    { "kind": "context", "source": "userReported", "text": "You walked past the usual shop.", "confidence": "high", "supportingInputIDs": ["userText"] },
    { "kind": "thought", "source": "userReported", "text": "You thought, “one won’t matter”.", "confidence": "high", "supportingInputIDs": ["userText"] },
    { "kind": "thought", "source": "claudeInterpretation", "text": "This may have been a negotiation thought.", "confidence": "low", "supportingInputIDs": ["userText"] }
  ],
  "observation": "The craving may have begun building during the transition out of work.",
  "suggestedEarlierPoint": { "label": "As work ends", "reason": "This was the earliest supported context in the replay." }
}
```

If `userText` is empty/whitespace → **no Claude call**; deterministic replay only.

---

## §6. Validation (server `replayValidate.js` + in-app `ReplayValidator`, identical rules)

Fail closed — an invalid response is dropped and the deterministic replay is shown. Reject:

- `schemaVersion != 1`.
- `events.count > 6` (lead-up cap) or any event missing a field.
- `event.kind ∉ allowedEventKinds` (i.e. reject `craving`/`intervention`/`outcome` — those
  are the engine's).
- `event.source ∉ allowedSources` (reject `appRecorded` from Claude).
- `event.supportingInputIDs` empty, or ⊄ `allowedInputIDs` (only `userText` allowed).
- **Any `timestamp` present on a Claude event** → invented time.
- `event.text` empty, > 160 chars, or control chars.
- `observation` > 200 chars or control chars; `suggestedEarlierPoint.label` > 60,
  `.reason` > 200.
- **Causal language** anywhere (text/observation/reason), case-insensitive:
  `caused`, `causes`, `because`, `the trigger was`, `started when`, `made you`, `proves`,
  `proved`, `led to`, `due to`, `this is why`.
- Shared **denylist** (`ProhibitedLanguage` / `firstDenylistHit`): predictive, medical,
  diagnostic, shame, absolutism.
- `confidence ∉ {low, medium, high}`.

`supportingInputIDs` must reference an id that is actually present in the request (e.g. can't
cite `userText` if the request carried none — but Claude is only called when text is
present, so `userText` is the sole allowed id).

---

## §7. Earlier-intervention semantics & prepared-action handoff

The suggested earlier point is a **cautious label + reason** only. Acting on it does NOT
let Replay invent a schedule. "Prepare earlier next time" routes to the **existing**
Engine-owned prepare path (`canPrepareForTomorrow` / `onPrepareForTomorrow`, i.e. the same
consented pre-arm the close screen already offers). The Engine remains the source of truth
for the actual prepared action; Replay only *suggests* and *hands off*. If the Engine has no
risk window to prepare, the handoff shows the same honest "not yet" confirmation the close
screen uses — never a silent no-op, never a fabricated reminder.

---

## §8. UX (calm reconstruction, not interrogation)

Entry points: (a) `ClosedView` after a craving closes — "Replay this moment"; (b) a craving
detail screen (structured-only); (c) optional from Personal Patterns. No question is forced
on the user immediately after a lapse — the replay is offered, never demanded.

Flow: tap → short calm loading → vertical timeline (4–7 events) → "What Puffley noticed"
(one cautious observation) → "Prepare earlier next time" (§7). The user can: edit or remove
any `userReported` event; mark a `claudeInterpretation` as inaccurate (removes it); dismiss
the replay; create a prepared action from the earlier point.

Provenance is **visually distinct**: `appRecorded` (solid/plain), `userReported` (quoted /
"you said"), `claudeInterpretation` (visibly tentative — muted, "Puffley's reading",
low-confidence marker). The UI never renders an interpretation with the same weight as a
fact. Thin data → "There isn't enough detail to reconstruct this moment yet." (no fabrication).

All copy comes from `ReplayCopy` (deterministic, denylist-safe); the UI invents no strings.

---

## §9. Safety

`CrisisScreener.isCrisis(rawText)` runs BEFORE any `/v1/replay` send (and again in the
provider as defence in depth). On a hit: suppress the entire replay, show the existing
locale-aware `CrisisResourceView`, do NOT analyse the sequence. Reuses all existing consent
(`claudePreferences.claudeEnabled`), proxy + shared secret, validation, denylist,
fail-closed, and data-minimisation behaviour unchanged.

---

## §10. Ownership map (non-overlapping)

- **Orchestrator (this session):** contract; frozen domain types (`ReplayTypes.swift`);
  `OnDeviceReplayBuilder` (§4) + `ReplayCopy`; `ReplayWire` (request/response + `ReplayValidator`);
  `HTTPReplayProvider` (§5/§6) + `ReplayProvider` protocol + `DeterministicReplayProvider`;
  `ReplayState` (`@MainActor @Observable`, edit/remove, merge, handoff); server
  `replayPrompt.js` + `replayValidate.js` + `index.js`/`selftest.js` registration; `CravingState`
  ephemeral raw-text retention + `replayInput`; demo seed (DEBUG ephemeral replay-text side
  channel); `PuffleyApp` wiring + DEBUG `-cravingReplay` route; integration.
- **Agent A — domain tests** (`PuffleyTests/Craving/Replay/`): ordering; provenance
  preservation; no invented timestamps; fact vs interpretation separation; sparse-data
  suppression; causal-language rejection; raw-text non-persistence; edit/remove; "I vaped"
  path; prepared-action handoff; crisis suppression; hostile Claude output; malformed JSON;
  timeout/offline fallback. Deterministic `OnDeviceReplayBuilder` truth-tables + validator fuzz.
- **Agent B — UI** (`Puffley/Features/Craving/Replay/Views/`): `ReplayView` timeline,
  visually-distinct provenance, sparse state, "What Puffley noticed", edit/remove
  affordances, "Prepare earlier next time"; previews + accessibility tests (Dynamic Type
  XXL, VoiceOver labels, Reduce Motion).
- **Agent C — adversarial (after integration):** unsupported inference, timestamp/timezone/
  calendar edges, raw-text retention audit, crisis suppression, hostile output beyond A's
  set, full simulator walkthrough, Release verification.

---

## §11. Completion criteria

Every event has visible provenance · no invented events · facts vs interpretations visually
distinct · sparse data → no fake narrative · "I vaped" safe & useful · crisis suppresses
replay · raw words not persisted (default = never) · earlier point cautious & Engine-approved
· replay can create a prepared action · all demo findings from real seeded records · Debug +
Release build · full suite passes · feature visually verified.
