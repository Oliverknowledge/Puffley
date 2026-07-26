# Real-World Recovery Agent — Design Contract

Branch: `feature/real-world-agent` (off `main`, independent, NOT merged).

Goal: move Claude from *narrating self-reported logs* to *interpreting messy
real-world context and proposing one gated, user-confirmed recovery action* —
without weakening the Recovery Engine boundary, fail-closed behaviour, privacy,
or consent. Claude proposes; the deterministic engine decides and executes.

## Why (audit summary)
All five current Claude touchpoints (`/v1/understand`, `/v1/moment`,
`/v1/patterns`, `/v1/replay`, `/v1/prepare`) are narration / classification /
templating over facts the engine already computed — removing Claude today costs
polish, not usefulness. This feature makes Claude do reasoning code can't: fuse a
departure event + time + history + plan + outcomes into one confidence-aware,
evidence-grounded action proposal.

## Architecture (frozen)
```
real-world signal (device)
 → locally-derived RiskSignal + coarse RiskContext   (no raw coordinates)
 → Claude proposal (AgentProposalWire)               (fail-closed proxy)
 → AgentProposalValidator                            (reject off-spec → silence)
 → AgentActionPolicy.decide                           (deterministic gates)
 → user confirmation (AgentNudgeView)                 (cancellable, "why" shown)
 → Recovery Engine starts the prepared pause          (execution authority)
 → AgentAuditRecord                                    (provenance)
```

## Signal schema (`RiskContext.swift`)
- `RiskSignal`: `leftSavedWorkRegion` | `enteredUserMarkedTriggerArea` |
  `commuteStarted` | `arrivedHome`. Derived on device; raw location never leaves it.
- `RiskContext`: user-labelled `placeLabel`, coarse `localHour`/`weekday`,
  `priorCravingsInContext`, `preparation` (+ delay minutes), coarse
  `recentResisted`/`recentLapsed`, `firedAt` (freshness only), `evidenceIDs`.
  **This is the only payload Claude sees.**
- `AgentActionID`: closed allowlist — v1 = `startPreparedPause` only.

## Claude contract (`AgentProposal.swift`)
Strict JSON: `contextInterpretation`, `confidence` (low|medium|high),
`supportingEvidenceIDs`, `proposedActionID`, `userFacingReason`.
`AgentProposalValidator` rejects: unknown confidence, off-allowlist action, empty/
over-long reason, evidence IDs not a subset of the engine's, and predictive/
coercive language (`ProhibitedAgentLanguage`). `DeterministicAgentFallback`
proposes only on unambiguous evidence (≥3 prior cravings + prepared), else silent.

## Deterministic policy (`AgentActionPolicy.swift`) — ordered gates
crisis → consent (opt-in, off by default) → location permission → allowlist →
confidence ≥ threshold (default medium) → context freshness (default 5 min) →
historical support (≥1 prior) → action feasibility (prepared plan) → cooldown
(default 3 h). Pass → `.surface` one nudge + `AgentAuditRecord`. Otherwise
`.suppress(reason)` — silent, recorded. Handles: permission denied, low
confidence, no history, stale event, flapping/repeated transitions, unprepared,
crisis, opt-out, offline (fallback).

## Location ethics
User-labelled places only; no inferred semantic labels as fact. No raw
coordinates to Claude. Every proactive message shows its reason
("Because you left your saved work location during a window that has preceded
previous cravings."). Never "we know you're about to vape."

## Status
- **Implemented + tested:** signal schema, Claude contract + validator +
  fallback, deterministic policy (25 unit tests, all gates/errors), the
  confirmation nudge UI with visible provenance, and a demo route
  (`-agentLeavingWork`) — screenshot-verified.
- **Next (not yet built):** the `CLLocationManager` geofence source + user place
  labelling, the `/v1/agent` proxy endpoint + prompt, Settings opt-in, Live
  Activity on accept, and starting the real prepared pause from `accept()`.
  The loop's brain and safety boundary are done; these are the wiring layers.

## Second selected concept (designed, not yet built)
**Trigger-Shift Detector** — Claude detects a *shift* in trigger patterns across
weeks (before the user notices) and proposes adjusting the pre-arm window; one
confidence-aware insight, near-zero privacy risk, longitudinal reasoning code
can't replace. Reuses the same validate→gate→provenance spine.
