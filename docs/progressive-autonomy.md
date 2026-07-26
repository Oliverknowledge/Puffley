# Progressive Autonomy — design & implementation

**Philosophy:** Puffley's goal is not engagement — it is to *disappear*. Early, the
user teaches Puffley; later, Puffley quietly supports the user. The interface should
literally get **simpler** as confidence grows, and become **exploratory again** when
life changes. Confidence is always earned from evidence, never faked. This model
sits **above** the Recovery Engine and Claude — it changes only how much Puffley
*asks vs. does*, never what the deterministic engine is allowed to execute.

## Smallest architectural change (what was actually built)

One new pure type — `RecoveryAutonomy` — plus a stage carried onto the agent nudge.
No engine rewrite, no new persistence, no safety boundary touched.

- `AutonomyStage { learning, assisted, trusted, adaptive }`
- `RecoveryAutonomy.assess(contextLabel:episodes:now:)` → `AutonomyAssessment(stage, confidencePercent, …)`. Deterministic from a context's **resolved episodes**: coverage (how many), consistency (how one-sided the outcomes are), recency (stale evidence stops granting trust), and a **break** detector (a settled pattern whose latest outcome flips → drop to `adaptive`).
- The Leaving-Work agent computes the stage from real episodes and the nudge **renders differently per stage** — the surface shrinks as autonomy rises and turns curious when it falls.

Confidence is honest by construction: it can only rise with consistent, recent
evidence, and the break detector forces curiosity instead of false certainty.

## The four stages (behaviour, not just copy)

| Stage | Earned when | Nudge behaviour |
|---|---|---|
| **Learning** | <3 resolved episodes | Full ask: "Puffley noticed…", reasoning + alternative, "Start your prepared pause?" — explains itself, asks permission. |
| **Assisted** | ≥3 episodes | Same full surface today; the roadmap adds one-tap confirmation ("Was this another stress moment? Yes/No"). |
| **Trusted** | ≥5 recent, ≥70% consistent | Surface **shrinks**: "Puffley handled this / Your 5‑minute pause is ready to go", one quiet line of reasoning, one button ("Start it"). Puffley did the work. |
| **Adaptive** | a settled pattern's latest outcome breaks it | Certainty **drops**: "Puffley's less sure lately / Something feels different", one honest question, pause still offered. Learning restarts. |

Verified on-device: the trusted card is materially shorter than the learning card;
the adaptive card leads with a question, not a verdict.

## Screen scoring (Keep / Shrink later / Remove later / AI-generated later)

| Screen | Verdict | Rationale |
|---|---|---|
| Today / Now | **Keep** | The home; at Trusted it should gain a one-line "I've prepared today's recovery" and hide manual controls. |
| Craving flow (recommend→escalate→support) | **Keep** | Core safety path; must stay fully available at every stage. |
| Agent nudge | **Keep (now stage-aware)** | The peak; already matures with autonomy. |
| "What changed" card | **Keep** | The learning made visible. |
| Prepare tab (risk window + Prepare-with-Claude) | **Shrink later** | At Trusted, collapse to "Tomorrow's pause is ready" with an *Edit* affordance; manual timing/ordering → advanced. |
| Reflection ("tomorrow's number") | **Shrink later** | At Trusted, pre-fill and one-tap confirm instead of a stepper. |
| Personal Patterns | **Keep** | Honest evidence; unchanged by stage. |
| Replay | **Keep (on-demand)** | Depth, not spine. |
| Progress / Learn charts | **Keep** | Retrospective; unchanged. |
| Settings → craving-option ordering, reminder selection | **AI-generated later** | At Trusted these become AI-proposed with one-tap confirm; manual = advanced options. |
| Manual "prepare a delay" controls | **AI-generated later** | Trusted auto-prepares; user edits only if needed. |

Principle applied: *"If Puffley understood this user well, would this screen still
need to exist?"* — if no, it shrinks, is auto-generated, or moves to advanced.

## Backend autonomy architecture

```
Episodes (real, per context, with CravingTrigger descriptor)
        │
        ▼
RecoveryAutonomy.assess(context)  ── deterministic, pure, tested
        │  → stage + confidence%
        ▼
Consumers change behaviour by stage (NEVER the engine's authority):
  • Agent nudge     → surface size + framing (built)
  • Preparation     → auto-prepare vs. propose vs. ask (roadmap: shrink Prepare)
  • Reflection      → pre-fill + confirm vs. open input (roadmap)
  • Reminders/order → AI-proposed + confirm vs. manual (roadmap)
Claude still proposes · the Recovery Engine still executes · policy still gates.
```

Per-context confidence is derived on demand from the shared `PersonalRecoveryState`
episodes — no extra stored state, so nothing to migrate or corrupt. If in future we
persist a confidence cache, it must be reconstructable from episodes (event-sourced)
and cleared with the recovery state.

## UI evolution map

- **Week 1 (Learning):** full nudges that explain; user saves the Work region, tags what's hard, prepares plans. Maximum explanation, nothing automated.
- **Week 2 (Assisted):** Puffley proposes the likely trigger; user mostly confirms (one tap). Fewer open questions.
- **Month 1 (Trusted, per strong context):** "Your pause is ready to go." The Prepare/Reflection surfaces collapse to confirmations. The Today screen carries a single "I've prepared today's recovery."
- **Month 3 (Maintenance):** Puffley is mostly quiet; it pre-arms known windows and only surfaces for the unexpected. Visible controls at their minimum.
- **Month 6 (Adaptive as life changes):** a new job / move / schedule breaks a settled pattern → Puffley becomes curious again for *that* context only, asks one question, and re-learns — while staying trusted everywhere it's still earned.

The product matures, not just the data.

## Highest-ROI subset implemented before the hackathon

Implemented (real, tested, demoable): the `RecoveryAutonomy` model + the **stage-aware
agent nudge** (Learning → Trusted → Adaptive). This is the single most concentrated
proof of the thesis — in one on-screen moment a judge sees Puffley *earn responsibility*
(the surface shrinks to "I've handled this") and *stay honest* (it turns curious when
the pattern breaks). Everything else in the map is deliberately left as design, to
avoid destabilising the tested Prepare/craving/Reflection flows before the demo.
