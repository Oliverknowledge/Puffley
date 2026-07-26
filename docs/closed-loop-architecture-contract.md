# Closed-Loop Recovery Architecture — Contract

Branch: `feature/closed-loop-recovery` (off `feature/real-world-agent`). Goal: make
Puffley one closed-loop system — Sense → Interpret → Decide → Act → Observe →
Learn → Update plan → Sense — instead of independent features that display
insights and drop them.

## 1. Audit — current data flow (where information dies)

Persistence is **six separate SwiftData stores** (Craving, DailyTarget, Onboarding,
Preparation, Puff, VapeSession). There is exactly **one real loop**:

```
puff/craving logs → RecoveryEngine.riskWindow → PreparationEvidenceBuilder → pre-arm reminder
```

Everything else is **orphaned** (displayed, never reused):

| Output | Consumed downstream? |
|---|---|
| Craving Replay edits (`editText`/`markInaccurate`) | ❌ in-memory only, never persisted, never feeds Patterns |
| Personal Patterns findings | ❌ display only — Preparation reads `riskWindow`, not findings/hypotheses |
| Claude `/v1/patterns` overview | ❌ narration (we had to suppress it for duplication) |
| Real-world agent `AgentAuditRecord` | ❌ nothing consumes the outcome |
| `/v1/understand` trigger, `/v1/moment`, `/v1/replay` | ❌ narration; no state change |

Conflicting confidence models: `RecoveryInsight.confidence`, `AgentConfidence`,
Patterns "Early/Moderate observation", planner confidence — four scales that don't
compare. The `Craving` record is the closest thing to an episode but is
craving-only (no signal/interpretation/decision/learning link).

**Before:** fan-out of features writing to private stores; insights terminate at a
view. **After (target):** every feature reads/writes ONE `PersonalRecoveryState`
through audited transitions.

## 2. Shared source of truth — `PersonalRecoveryState` (implemented + tested)

One `Codable` value type: `hypotheses`, `highRiskContexts`, `learningQuestions`,
`experiments`, `recentEpisodes`, `allowedActionIDs`, `version`. One unified
`RecoveryConfidence` (insufficient<low<medium<high) replaces the four scales. Only
`RecoveryStateReducer` mutates it; Claude never does.

## 3. Episode lifecycle — `EpisodeSummary`

sensedSignal → source/provenance → interpretation → proposedActionID → accepted?
→ outcome? → learningApplied. One record traces first signal → next-plan change.

## 4. State-transition model (implemented + tested)

`RecoveryTransition`: evidenceAdded · hypothesisCreated · hypothesisStrengthened ·
hypothesisWeakened · hypothesisRejected · triggerShiftDetected ·
learningQuestionCreated · experimentStarted · experimentCompleted · episodeRecorded ·
planUpdated · **noChangeInsufficientEvidence**. Applied by a pure reducer that
produces a `RecoveryTransitionRecord` (provenance). The log is event-sourced —
replay reconstructs any state; dropping the tail reverses it.

## 5. Claude contract (implemented + tested)

`ClaudeTransitionProposal { schemaVersion, proposedTransitionKind,
evidenceReferences, confidence, provenance, uncertainty, allowsNoChange, payload }`.
`RecoveryTransitionValidator` ACCEPTS, MODIFIES (→ noChange when evidence is thin),
or REJECTS (unsupported schema, unknown kind, ungrounded evidence, below-confidence
strengthen, missing target). **Claude never persists** — the validator + reducer
are the only writers.

## 6. Persistence & migration (planned)

Persist `PersonalRecoveryState` as one versioned document (+ the transition log for
audit). `version` gates migration. The six feature stores remain for raw records;
the recovery state is the derived shared model. Data deletion wipes the document +
log; nothing leaves the device; Claude sees only derived, evidence-checked fields.

## 7. Required closed-loop behaviours → transitions
- **Replay → Learning:** a completed replay emits validated candidates → evidenceAdded /
  hypothesisCreated / learningQuestionCreated / noChange.
- **Learning → Preparation:** hypotheses + highRiskContexts feed the plan; UI shows
  "This plan changed because…" with episode/evidence IDs.
- **Preparation → Action:** plans generate reminders / Live Activity / prepared pause
  (a reminder is an execution mechanism, not a feature).
- **Action → Outcome:** every proactive action records why/evidence/surfaced/accepted/
  completed/outcome (the agent's `AgentAuditRecord` → `episodeRecorded`).
- **Outcome → Model:** passed/vaped updates hypothesis confidence + experiment state,
  or explicit noChange.

## 8. User-facing loop (planned)
After a meaningful episode: **What happened · What Puffley learned · What changes
next** ("No change yet — we need more evidence." / "One question would help." /
"Tomorrow's plan has been updated."). Never descriptive AI output without whether
the system changed.

## 9. Navigation (to evaluate): Prepare → Recover → Learn → Prepare, so Replay,
Patterns, and hypotheses read as views into one learning system.

## Status (honest)
- **Implemented + tested (12 tests):** the shared `PersonalRecoveryState`, the
  transition reducer + records (event-sourced, reversible), and the Claude
  proposal + deterministic validator. This is the source-of-truth heart every
  feature will consume.
- **Staged (not yet built):** persistence store + migration; wiring Replay →
  learning, Patterns/Preparation reading the shared model, the agent outcome →
  `episodeRecorded`; the "what changed & why" UI; the Prepare/Recover/Learn
  navigation; the full 11-step demo + low-confidence/rejected/lapse/offline/stale
  paths; and the remaining test categories. These are the next verified increments.
