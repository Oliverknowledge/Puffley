# Puffley MVP — Consensus Plan (RALPLAN-DR, SHORT mode)

**Status: PENDING APPROVAL** — no implementation has begun.

- Source spec: `/Users/oliver_stevenson/Documents/puffley/.omc/specs/deep-interview-puffley-mvp.md` (ambiguity 11.5%, PASSED)
- Prior draft: `/Users/oliver_stevenson/Documents/puffley/.omc/drafts/puffley-mvp-consensus-draft.md`
- Repo state: greenfield, empty, no commits
- Mode: SHORT (no `--deliberate` flag, no high-risk signal — on-device consumer app, no PII egress, no payments)
- Iteration: 2 (post Architect + Critic review; Critic verdict on iteration 1 was REVISE)

---

## A. RALPLAN-DR Summary

### Principles

1. **The taper loop is the product.** Onboarding → track → craving → reflect → target → repeat. Anything that does not close that loop is cut. Every screen must be reachable within the loop.
2. **Honest data over flattering data.** Estimates are marked, shown as estimates, and never aggregated into a number that implies precision. (Spec constraint: "Data honesty".)
3. **Progress is a trend, never a streak.** A bad day changes one point on a line; it never resets, zeroes, or hides accumulated progress. (Spec R7.)
4. **Non-punitive by construction.** "Gave in" is a data point with neutral typography and neutral colour. There is no red, no broken-chain iconography, no loss language anywhere in the app.
5. **The domain is pure Swift; persistence is an implementation detail.** Taper math, summaries, and export serialisation must be computable and testable with zero SwiftData imports.
6. **[NEW — iteration 2] The plan must move under normal use.** The modal user action is *confirming the suggested target*. Any rule that makes the modal action a state change is suspect. Confirming the curve must be a no-op on plan state, and the test suite must assert multi-day trajectories, not only single-step transitions.

### Decision Drivers (top 3)

| # | Driver | Why it dominates |
|---|--------|------------------|
| D1 | **Build envelope: days to ~1 week, solo, demo-quality** | Forces one target, zero third-party deps, materialise-on-demand over precomputed schedules, and a vertical slice by step 3. Kills any option requiring multi-day data collection before the app is useful. |
| D2 | **Taper correctness is load-bearing and demo-visible** | The taper curve is the only real algorithm in the app. If it is wrong or untestable, the Progress screen (the app's thesis) is unfalsifiable. Iteration 1 shipped a plan whose curve froze permanently under the most common user action and whose 17 unit criteria all passed anyway — because every one tested a single step. Multi-day trajectory assertions are now mandatory. |
| D3 | **Domain purity for export, testability, and portability** | *(Restated — see Changelog item 10.)* The spec requires storage access not to leak SwiftData types into feature code. The honest benefit is a pure, synchronously testable domain, a clean export serialisation path, and feature code that compiles without a persistence stack — **not** drop-in CloudKit swappability, which a DTO protocol does not deliver (CloudKit constrains the *schema*, not the call site). Drives a DTO-based store protocol, which costs mapping boilerplate — a real, accepted cost. |

### Viable Options — Taper Curve Algorithm

Given baseline `B` puffs/day, produce a declining `DailyTarget(d)`.

#### Option 1 — Linear decrement (fixed puffs off per week)

`target(d) = max(floor, round(B − k · d/7))`, `k` = fixed puffs/week.

| Pros | Cons |
|------|------|
| Trivially explainable: "two fewer per day each week" | Proportional severity escalates. B=60, k=6: week 1 cut is 10% of current; week 9 cut is 43% of current. The taper gets *harder* exactly when withdrawal is worst. |
| Guaranteed termination at a computable date | Requires either a user-chosen end date or an arbitrary `k`; both push a hard deadline into a product that explicitly rejected quit-by-date (spec Non-Goals). |
| Simplest possible unit tests | **Structurally incompatible with a user-adjustable anchor** — the decisive objection, see below. |

#### Option 2 — Proportional (geometric) decline, daily-smoothed, with floor — **SELECTED**

`rawTarget(d) = anchorValue · (1 − r)^(d/7)`, `target(d) = max(floorTarget, roundHalfUp(rawTarget(d)))`.

| Pros | Cons |
|------|------|
| **Structural (decisive): the rate is scale-invariant, so re-anchoring is well-defined at any value.** Under linear decrement, re-anchoring 60→30 at k=6/week silently doubles the proportional pace from 10%/wk to 20%/wk — at the user's most fragile moment, the app would secretly get harsher precisely when the user asked for relief. Linear decrement and a user-adjustable anchor cannot both be correct. Since reflection-driven re-anchoring is load-bearing (spec R5), geometric is forced. | Asymptotic — never reaches zero, so a floor and a termination story must be specified explicitly (done in R-1). |
| Each reduction is a constant *fraction of current use*, so the step is always subjectively the same size. This is a **reasonable analogy** to clinical dose-tapering guidance, which uses percentage-of-current-dose steps. *(Demoted from "grounded" — see Changelog item 12: those protocols involve objectively measured doses under supervision, whereas these are self-reported counts this plan itself marks as estimates. The analogy motivates the default rate; it does not carry the decision.)* | "You'll never finish" is a perceptual risk if the UI ever shows a projection to zero. Mitigated by never showing one (R-4/Risk 5). |
| Daily smoothing means day-over-day change is tiny (×0.985/day at r=0.10), so no jarring Monday cliff. | Slightly less intuitive to explain than "minus two per week". Mitigated by showing a 4-week preview number, not the formula. |
| Pure function of `(anchorValue, r, anchorDate, floor, date)` — exhaustively unit-testable. | |

#### Option 3 — User-chosen end date, curve derived to hit zero

**Invalidated:** this *is* quit-by-date mode wearing a taper costume. Spec Non-Goals explicitly rejects quit-by-date; R1 chose taper over quit on the merits. It also creates a visible failure deadline — the exact "one difficult day erases progress" dynamic R7 rejected.

**Selection: Option 2**, on the structural re-anchoring argument first and the proportional-severity argument second. Options 1 and 3 are invalidated on structural-incompatibility and spec-conformance grounds respectively, not on preference.

### Viable Options — Reflection ↔ Curve Interaction

*(Re-examined in iteration 2, then **resolved in iteration 3**. Iteration 1 compared Option C's mitigated form against Option A's unmitigated form — an unfair comparison flagged by both reviewers. Iteration 2 corrected the comparison but retained C. Iteration 3 adopts **Option A** on the user's explicit prioritisation of predictability, comprehension, trajectory stability, minimal hidden state, and lower MVP risk.)*

Definitions: `d` = today, `T` = the target the user submits for `d+1`, `c = curveTarget(d+1)`.

#### Option A — Day-only override, curve never moves — **SELECTED (iteration 3)**

Every reflection adjustment applies to `d+1` only, in **both** directions. The anchor is never moved by a reflection submission. The only paths that move the anchor are the consent-gated behavioural re-anchor offer and the deliberate "Adjust baseline" action — both explicit, both requiring the user to say yes.

| Pros | Cons |
|------|------|
| **Exhibits neither S1 nor S2 structurally, not by mitigation.** Confirming the curve is a no-op because *nothing* moves the anchor implicitly. There is no boundary condition to get wrong: `<`, `==` and `>` all take the same path. The absorbing-fixed-point defect that sank iteration 1 is not fixed here — it is **impossible to express**. | A user durably ahead of plan does not automatically get a faster curve. Capturing that requires the deliberate "Adjust baseline" action or a future symmetric offer. |
| **No hidden state changes.** The plan changes only when the user is asked and agrees. This is the property the user prioritised, and it is the one C could not offer. | Sustained genuine progress does not compound on its own; the curve keeps its original pace until explicitly re-anchored. |
| Smallest possible state machine: one code path, one test file, near-zero surface for the class of defect that sank iteration 1. Prefill choice can no longer perturb plan state at all, so S2 collapses from a correctness risk to a UX preference. | Slightly "deaf" in the thriving direction. Accepted: an explicit control the user can find beats an automatic one they cannot predict. |
| **Comprehensible in one sentence:** "your plan is your plan; changing a single day changes only that day." | |

#### Option B — Full re-anchor on every adjustment (+ mitigation)

Any adjustment becomes the new anchor. **Mitigation attempt:** clamp the anchor so it can never exceed the original curve.

**Rejected.** Unmitigated it has a fatal upward ratchet — one hard day permanently flattens the plan. The clamp mitigation removes the upward ratchet but converts B into "downward-only re-anchor on every submission", which is exactly Option C's failure mode in a more aggressive form: under prefill-with-actual it collapses, and it re-anchors on *any* downward noise with no consent step. Mitigating B turns it into a worse C.

#### Option C — Asymmetric anchor, "ratchet down freely, ratchet up only by consent" — **REJECTED (iteration 3)**

- `T < c` → new anchor `(T, d+1)`, `source = .reflectionReanchor`. **Strict.**
- `T == c` → **no-op on plan state.** Record `DailyTargetRecord(d+1, T, source: .reflectionConfirm)`; `anchorValue` and `anchorDate` remain byte-identical.
- `T > c` → applies to `d+1` only, `source = .reflectionOverrideUp`. Anchor untouched.
- Reflection prefills `c`, never today's actual count.
- Downward moves larger than one pace-step (`> r × current`) require a neutrally-framed confirmation.
- The consent-gated re-anchor offer fires on a **behavioural** condition (see R-1c), not on override count.

| Pros | Cons |
|------|------|
| Hard days cost nothing permanent; sustained genuine progress compounds without a prompt; sustained mismatch is corrected with explicit consent. | **Symmetric downward ratchet** — the mirror of the flaw that killed B, and one iteration 1 never acknowledged. Any downward submission is permanent and uncorrectable except via the consent prompt. Under prefill-with-actual this compounds daily noise into collapse (verified: B=60, r=0.10, cv∈{0.10,0.30} → median day-84 target 1–3 against an intended 17). |
| Three code paths, all in one pure function with a dedicated test file. | The downward ratchet is *bounded, not eliminated*, by three mitigations: curve prefill (the ratchet is never fed by noise), the large-drop confirmation (a single fat-finger cannot halve the plan), and `floorTarget` (it cannot reach 0). |

**Why C was rejected in iteration 3.** Iteration 2's argument for C was that it makes *staying ahead of plan* free and automatic, whereas A requires an explicit action to capture it. That argument is real but it was outweighed once the decision criteria were stated explicitly. C's automatic compounding **is** a hidden state change: the plan silently becomes permanently harder as a side effect of a routine daily submission. Every defect this plan has found — the absorbing fixed point, the noise ratchet, the retroactive history rewrite — traces to the same root, which is that C lets a routine action mutate durable plan state. A removes the root rather than bounding its symptoms.

The three mitigations C required (curve prefill, large-drop confirmation, `floorTarget`) existed **only** to bound a hazard A does not create. Two of them are deleted in iteration 3: the large-drop confirmation and its tests are removed entirely, since a day-only override cannot compound and needs no guard. Curve prefill is retained, but demoted from a correctness requirement to a UX default.

**The accepted cost:** a user consistently beating the curve keeps the original pace until they explicitly re-anchor via "Adjust baseline". A symmetric "you're ahead — want a faster pace?" offer would close this and is recorded as a follow-up, **deliberately not in MVP scope** — it is a second consent-gated flow, and the user's stated priority was lower implementation risk.

---

## B. Resolutions to the 5 Open Questions

### R-1. Taper curve algorithm (LOAD-BEARING)

**Model.** A `TaperPlan` is `(anchorValue: Double, anchorDate: Date, weeklyReductionRate: Double, floorTarget: Int)`.

`anchorValue` is **always stored in the continuous (Double) domain**. It is never assigned a rendered integer target. Rendering is a terminal operation applied at display time only.

```
daysSinceAnchor(d)  = max(0, calendarDays(from: anchorDate, to: d))   // whole days, user's calendar, local midnight
rawTarget(d)        = anchorValue * pow(1 - weeklyReductionRate, Double(daysSinceAnchor(d)) / 7.0)
curveTarget(d)      = max(floorTarget, Int(roundHalfUp(rawTarget(d))))
```

**[FIX — iteration 2 final] `anchorDate` is the onboarding day itself, not the first full day after it.** With `anchorDate = onboardingDay`, `daysSinceAnchor(day 0) = 0` and `curveTarget(day 0) == round(B)` *by construction*. The `max(0, …)` clamp then becomes a **defensive assertion** rather than load-bearing logic. Iteration 2's earlier formulation (`anchorDate` = first full day after onboarding) made the clamp load-bearing: on the onboarding day `daysSinceAnchor = −1`, yielding a target *above* baseline (B=60, r=0.10 → 61; B=200 → 203), which the clamp then had to suppress. Deriving the identity structurally is strictly safer than clamping into it, and — critically — it removes the mechanism by which a forward-dated anchor can be evaluated against past dates (see the `resolveTarget` fix below).

**Defaults.**
- `weeklyReductionRate` chosen at onboarding: Gentle `0.05`, Steady `0.10` (default), Faster `0.15`.
- `floorTarget = 1`.
- `anchorValue = Double(B)`; **`anchorDate` = the onboarding day** (`daysSinceAnchor(day 0) = 0` ⇒ `target(day 0) == B` by construction).
- Day 0 target equals `B` exactly (the first day is for calibration).

**Grounded vs judgement:**
- *Structural (strongest):* proportional over linear, because only a scale-invariant rate is compatible with a user-adjustable anchor. See Option 2.
- *Reasonable analogy (weaker than iteration 1 claimed):* the ~10%/week default rate, by analogy to NRT reduce-to-quit reaching ~50% of baseline around week 6 (`0.9^6.6 ≈ 0.50`). Clinical opioid/benzodiazepine taper guidance is a **loose** analogy only — supervised, objectively-dosed regimes versus self-reported estimates.
- *JUDGEMENT CALL — unconfirmed by user:* the three-preset framing (5/10/15%), `floorTarget = 1`, the "day 0 = baseline" rule, and the entire asymmetric-anchor scheme in R-1c.

**Floor and termination semantics.**
- Target never renders below `floorTarget` (1). The app **never auto-sets a target of 0** — auto-zeroing converts a taper into abstinence enforcement, which R1 rejected.
- When `rawTarget(d) < 1.0` on **3 consecutive days**, Reflection surfaces a one-time, dismissible **Final Step** card: *hold at 1/day*, *set target to 0*, *keep tapering my own way*. Default if ignored: hold at 1/day indefinitely. Choosing 0 sets `floorTarget = 0`, reversible from settings.
- No plan end date, no "days remaining" UI. Progress projects the target line forward **14 days maximum** and never to zero.

#### R-1c. Reflection interaction — **Option A (adopted, iteration 3)**

```
REFLECTION PREFILL:
  the field for date d+1 is pre-filled with
      TaperCurve.reflectionPrefill(for: d+1, plan: plan)   // named domain entry point
  which is a named alias for curveTarget(_:plan:).
  It is NEVER pre-filled with today's actual count.
  ReflectionViewModel MUST call this function and no other source.
  NOTE (iteration 3): under Option A the prefill can no longer perturb plan
  state, so this is now a UX default rather than a correctness requirement.
  It is retained because prefilling the actual count would still nudge the
  user toward ratifying a bad day as a plan.

onReflectionSubmit(chosenTarget T, forDate d+1):
  c = curveTarget(d+1)
  precondition: T >= plan.floorTarget

  // OPTION A: ONE PATH. Direction is irrelevant. The anchor is NEVER touched.
  persist DailyTargetRecord(
      d+1, T,
      source: (T == c) ? .reflectionConfirm : .reflectionOverride
  )
  // plan.anchorValue and plan.anchorDate remain BYTE-IDENTICAL in every case.
  // The override applies to d+1 only; d+2 returns to curveTarget.

resolveTarget(for date x):
  persisted DailyTargetRecord for x, if one exists   // overrides win, immutable history
  else if x < plan.anchorDate:                        // [FIX] NEVER extrapolate backwards
      // Unreachable by construction once (a) below holds. Treated as a
      // programming error, not a silent fallthrough. Assert in debug.
  else curveTarget(x)                                 // materialise-on-demand, forward only

MATERIALISATION RULE (a) — [FIX, iteration 2 final]:
  any past-or-present day that is rendered, summarised, or exported
  MUST have a DailyTargetRecord persisted at first materialisation,
  with source = .curveMaterialised. Once written it is immutable.
  Consequence: every day <= today has a persisted record, so a later
  anchor move cannot change any already-rendered target.

RE-ANCHOR OFFER (behavioural trigger — detection does not require opening reflection):
  window = the trailing 7 CALENDAR days (not the last 7 logged days)
  if actualCount(day) > resolveTarget(day) on >= 5 of those 7 calendar days:
      SURFACE an offer. The offer alone changes NOTHING.
      "Your plan is moving faster than you are.
       Reset the pace from where you are now?"   [Reset]  [Not now]

  // [FIX, iteration 3] CONSENT IS MANDATORY BEFORE ANY PLAN CHANGE.
  // The trigger decides only WHETHER TO ASK. It never writes plan state.
  on [Reset]   -> anchorValue = median7(actual), anchorDate = tomorrow, r unchanged
                  persist DailyTargetRecord(tomorrow, .., source: .behaviouralReanchor)
  on [Not now] -> no plan state changes; offer dismissed for this reflection
                  presentation (durable cross-session suppression deferred — amendment A1)
  on IGNORED   -> no plan state changes; treated exactly as [Not now]
                  (an unanswered offer is NEVER an implied yes)
```

**[REMOVED — iteration 3] The large-drop confirmation is deleted entirely.** It existed solely because Option C made a downward submission *permanent*, so a fat-finger entry could halve the plan forever. Under Option A a downward submission affects one day and expires, so there is nothing to guard against and no justification for interrupting the user.

This also retires the S9 defect rather than fixing it. For the record, S9 was: the threshold `T < currentTarget × (1 − r)` fires on a **one-unit** drop whenever `r × currentTarget < 1` (r=0.05 → targets 1–19; r=0.10 → 1–9; r=0.15 → 1–6), so B=20 on Gentle would have shown a false *"bigger step than usual"* modal on every decrement from **day 4**. Iteration 2-final corrected it with an absolute clause. Iteration 3 deletes the feature, which is strictly better: the safest guard is one that isn't needed. Acceptance criterion and test 20 are removed with it.

**Reflection input is constrained to `T ≥ floorTarget`.** *(Retained from iteration 2-final; its severity is much reduced under Option A.)* Under Option C a submitted `T = 0` set `anchorValue = 0.0` and, because the curve is multiplicative, pinned the plan at zero **forever** from a single stray tap. Under Option A a submitted 0 would affect one day and expire — a nuisance, not a catastrophe. The constraint is kept anyway: a 0 target is never a coherent thing to show a user on a taper, and the bound costs one line. (Reaching 0 legitimately remains available only through the Final Step card, which sets `floorTarget = 0` deliberately and reversibly.)

**[FIX — iteration 2 final] The history invariant, stated over the surface that actually renders it.** Iteration 2 stated this invariant over persisted `DailyTargetRecord`s only — but the app renders history through `resolveTarget`, which fell through to `curveTarget` for any day lacking a record. The invariant as written did not cover the surface it was meant to protect. The correct statement is:

> **Re-anchoring on day N changes no value returned by `resolveTarget(x)` for any `x ≤ N`.**

This is the load-bearing form. It holds over the *rendered* history, not merely the persisted subset. Without it, the failure is severe and silent: re-anchoring sets `anchorDate = d+1`, forward of every historical date, so under the `max(0, …)` clamp *every past date* evaluates at `daysSinceAnchor = 0` and returns `round(anchorValue)`. Verified: anchor (60, day 0) at r=0.10 renders days 0–13 as 60, 59, 58, 57, 56, 56, 55, 54, 53, 52, 52, 51, 50, 49; after accepting a re-anchor to 40 on day 13, the entire window re-renders as 40s.

The canonical victim is precisely the user the behavioural offer exists to protect: a struggling user never opens reflection, so has **zero** persisted records, accepts the offer, and watches their whole 14-day Progress target line flatten while every under-target marker flips. Both the persisted-record rule (a) and the `anchorDate = onboarding day` change above are adopted — (a) guarantees the records exist, and the anchor-date change removes the backwards-extrapolation mechanism entirely. Belt and braces, because this defect is invisible in single-day tests.

Past `DailyTargetRecord`s are **never retroactively recomputed** when the anchor moves. History is immutable; the curve governs only the future.

**Historical record — the defect Option A makes unexpressible (verified by simulation, three independent times).** Retained because it is the strongest argument for Option A and the reason the trajectory tests exist. Under Option C with an **inclusive** boundary `T <= c`, confirming the suggested target re-anchored to the *rounded integer* and reset `anchorDate` to `d+1`. Once `anchorValue × (1 − (1−r)^(1/7)) ≤ 0.5`, rounding returned the anchor unchanged forever: an absorbing fixed point. Freeze thresholds: r=0.05 → anchor ≤ 68.49; r=0.10 → ≤ 33.47; r=0.15 → ≤ 21.79. Consequences:

| B | r | day-84 target, `T <= c` | day-84 target, `T < c` | intended |
|---|---|---|---|---|
| 20 | 0.05 | **20 (never moved at all)** | 11 | 11 |
| 60 | 0.05 | **60 (never moved at all)** | 32 | 32 |
| 200 | 0.05 | 116 | 108 | 108 |
| 20 | 0.10 | **20 (never moved)** | 6 | 6 |
| 60 | 0.10 | 33 (froze at day 26) | 17 | 17 |
| 200 | 0.10 | 60 | 56 | 56 |
| 20 | 0.15 | **20 (never moved)** | 3 | 3 |
| 60 | 0.15 | 21 | 9 | 9 |
| 200 | 0.15 | 28 | 28 | 28 |

On Gentle, **any baseline below 68 never moved at all, for the life of the app**, while the onboarding preview card actively promised a specific 4-week reduction. On Steady the same held below 33.

**Under Option A this entire failure class cannot occur.** The mechanism required a reflection submission to write the anchor. No reflection submission writes the anchor, in any direction, so there is no boundary to get right, no rounding to accumulate, and no fixed point to reach. The confirm-every-day trajectory equals the pure curve **by construction** rather than by a verified boundary condition. Tests 11, 12 and 14 are retained regardless — they now guard the *property* rather than a specific arithmetic fix, and would catch any future change that reintroduces implicit anchor writes.

**Why the prefill matters (verified).** Prefilling with today's actual count makes the loop unstable even with the strict boundary, because every downward noise excursion re-anchors permanently and no upward excursion ever corrects it. Simulated at B=60, r=0.10 over 84 days, 200 seeds: median day-84 target **2 at cv=0.10 and 1 at cv=0.30**, against an intended 17 — i.e. collapse into de-facto abstinence enforcement, which R1 explicitly rejected. *(Recorded honestly: the Critic's independent simulation found the low-noise case freezing high rather than collapsing; our centring models differ. The verdict is identical in both — prefill-with-actual is unstable and its failure sign depends on modelling assumptions, which is itself a reason not to ship it.)* Prefilling `curveTarget(d+1)` reproduces the intended curve exactly under noise in both centring models.

**[FIX — iteration 2 final] Making the prefill rule enforceable rather than merely documented.** Iteration 2 claimed test 15 "fails loudly if prefill is ever changed to actual count". **It cannot.** Prefill is view-model state in `Features/Reflection/`, while test 15 exercises `Domain/`. Under the strict boundary, a domain-level simulation in which the user accepts the prefill is a **no-op regardless of what the prefill value is** — the `cv` parameter is decorative and the test passes either way.

This is structurally the *same* failure mode that let iteration 1 ship a frozen curve past 17 green criteria: **a criterion asserting a property the test cannot see.** Recognising the pattern a second time is the point of this pass.

The fix gives the property a surface the test can reach:
1. Add `TaperCurve.reflectionPrefill(for date: Date, plan: TaperPlan) -> Int` in `Domain/` — a named alias for `curveTarget`, existing solely so the prefill decision has a testable identity.
2. `ReflectionViewModel` calls **only** that function to populate the target field.
3. Test 15 submits `TaperCurve.reflectionPrefill(...)`, so changing the domain-side prefill breaks it.
4. **Plus a grep criterion** (required for sufficiency — (1)–(3) constrain the domain but cannot stop the view model reading `actualCount` directly): the target field initialises from `TaperCurve.reflectionPrefill` and from no other source, and `grep -rn 'actualCount' Puffley/Features/Reflection` shows no assignment into the target field.

### R-2. Onboarding depth

**Resolution: single-screen baseline capture with an optional guided estimator. No multi-day observation period. No questionnaire.**

Three screens:
1. **Privacy** — *"Your data stays on your device unless you choose to export it."* (spec privacy stance, verbatim).
2. **Baseline** — direct numeric entry with an **Estimate helper** disclosure: *times/day you pick up the vape* × *puffs each time* → product, pre-filled, user-editable.
3. **Pace** — Gentle / Steady / Faster, each with a live preview: *"In 4 weeks, about N a day."* Steady preselected.

Rationale: a multi-day observation phase delays the taper loop by ≥3 days, fatal in a ≤1-week build (D1), and contradicts *"Completing onboarding lands the user in a usable tracking state with a target set for today."*

Compensation for self-report error: the onboarding `Baseline` is stored with `isEstimate = true`, and a low-key **"Adjust baseline"** affordance re-anchors without penalty framing.

#### R-2a. "Adjust baseline" is the THIRD anchor write path — [FIX, iteration 2 final, highest-ranked finding]

This plan's entire iteration-2 thesis is **controlling what writes to `anchorValue`/`anchorDate`**. Iteration 2 enumerated exactly **two** writers (reflection submission, behavioural re-anchor offer) and tested both — yet R-2 introduced an "Adjust baseline" affordance and step 8 ships `AdjustBaselineView`, with **no criterion and no test governing what either does to the anchor**. Two competent developers will choose differently, and one of those choices re-runs the S8 history-rewrite across the entire visible window on day 5 of a new install. This is the exact defect class that sank iteration 1, sitting in the one path nobody instrumented. It is specified here.

**Semantics: treat "Adjust baseline" as an onboarding redo.**

```
onAdjustBaseline(newB):
  plan.anchorValue = Double(newB)
  plan.anchorDate  = tomorrow            // forward-dated, like onboarding
  plan.weeklyReductionRate unchanged     // pace is a separate decision
  source = .onboarding                   // it IS a baseline restatement
  // Materialisation rule (a) guarantees every day <= today already has a
  // persisted DailyTargetRecord, so rendered history is untouched.
```

**Scope — resolving the R-2/step-8 contradiction:** iteration 2 scoped the affordance to "the first 7 days" in R-2 while placing `AdjustBaselineView` in Settings with no time gate. **Resolution: Settings, no time gate.** A baseline can be discovered to be wrong at any point, the behavioural re-anchor offer is the *consent-gated automatic* path while this is the *deliberate manual* one, and a time-gated control that silently disappears on day 8 is worse product than one that is always where you left it. The "first 7 days" phrasing is withdrawn.

This makes exactly **three** legal writers to the anchor — reflection submission, the behavioural offer, and Adjust baseline — all enumerated in test 25.

### R-3. Session semantics

**Resolution: puffs are standalone-first. `PuffEntry.session` is optional and usually nil.**

- Logging a puff never requires a session; `+1`/`+5` are always one tap.
- If a `VapeSession` is open, a logged puff auto-attaches. No prompt.
- Sessions are an optional overlay for gap-between-sessions data.

Rationale: R4 was a friction-reduction round. Mandatory session membership would either double friction or fabricate synthetic sessions from time gaps (violating Principle 2).

Consequence: the *average gap between sessions* metric renders **"—"** with *"Start a session to see this"* whenever fewer than 3 sessions exist in the window. Never fabricated from puff timestamps. **Window:** the same 7–14 day window the Progress chart displays (see `open-questions.md` — the window was previously unstated).

#### R-3a. Session auto-close is LAZY, not scheduled — [FIX, iteration 2 final]

Iteration 2's criterion said a session left open across local midnight "auto-closes at 23:59:59", phrased as an **event**. There is no background task in this app and the process may be terminated at midnight, so **no timer can fire**. An executor reading that criterion will reach for a scheduled timer and ship something that works in the simulator and silently fails on device.

Specified as a **lazy evaluation on next launch or foreground**:

```
onLaunchOrForeground:
  for each session where startedAt < startOfToday AND endedAt == nil:
      session.endedAt   = 23:59:59 of the session's OWN start date
      session.autoClosed = true
```

**Post-midnight puffs do not attach to a stale session.** If the only open session began before today, the effective current session is `nil` and puffs logged after midnight are standalone. Attaching them to a session that will be retroactively closed hours earlier than the puff timestamp would produce records where `puff.timestamp > session.endedAt` — incoherent data, and a Principle 2 violation.

#### R-3b. Unlogged days are not zero-puff days — [FIX, iteration 2 final]

`DaySummary` was `(actual, target, underTarget, containsEstimates)`. A day the user genuinely did not vape and a day they simply never opened the app **both yield `actual = 0`**. Combined with the criterion that under-target days are marked clearly, this means **every unlogged day renders as a success**, and the weekly change card computes a real-looking percentage from fabricated zeros. That inflates precisely the metric the whole app exists to report, and directly contradicts "never fabricated" (Principle 2 / R-9).

**Fix:** `DaySummary` gains `hasAnyEntries: Bool`. Days with no entries of any kind:
- render as a **gap** in the actual line (no point, no zero-marker),
- are **never** marked under-target,
- are **excluded** from both weekly totals (this week and last week).

"No data" and "no puffs" are different claims and the app must not conflate them.

### R-4. iOS deployment target

**Resolution: iOS 17.0. Swift 5.9+, Xcode 15+ (16 preferred).** SwiftData requires 17; Swift Charts requires 16. Nothing needs an iOS 18-only API. *JUDGEMENT CALL:* if the demo device runs iOS 18+, raising to 18.0 buys better SwiftData predicate/migration behaviour — a cheap late-stage option, not taken by default.

Single app target, iPhone only, portrait only. Zero third-party dependencies.

### R-5. Delay timer duration

**Resolution: user-selectable presets `{2, 5, 10, 15}` minutes; first-run default 5, thereafter last-used (persisted). Not adaptive.**

5 minutes is the standard "Delay" interval in cessation practice (the 4Ds) and urges typically crest on a scale of minutes. **Adaptive is rejected**: adapting duration to predicted craving strength is craving forecasting, listed under spec Non-Goals.

Timer behaviour: in-app countdown; on foreground return it recomputes from `startedAt` (wall-clock, not accumulated ticks). Local notification at completion (permission requested lazily at first timer start; timer works fully if denied). Ending early routes straight to the outcome prompt and is **not** recorded as "gave in".

### R-6. Export file shape — [FIX, iteration 2 final]

Iteration 2 specified CSV *quoting*, *encoding* and the *`is_estimate` column* but never said what the **rows** were. Puffs and sessions have incompatible shapes, so a single denormalised file would require padding one entity's columns with nulls.

**Resolution: CSV export produces a folder of four flat files**, one per entity, each with a header row, RFC-4180 quoted, UTF-8, ISO-8601 timestamps:

| File | Columns |
|---|---|
| `puffs.csv` | `id, timestamp, count, is_estimate, session_id` (`session_id` empty when standalone) |
| `sessions.csv` | `id, started_at, ended_at, auto_closed` (`ended_at` empty when still open) |
| `cravings.csv` | `id, timestamp, intensity, delay_minutes, outcome` (`outcome` empty when nil) |
| `daily_targets.csv` | `date, value, source` |

JSON export remains a single `ExportBundle` file containing all entities. Both are offered through the same share sheet.

**Round-trip scope corrected:** iteration 2's criterion required JSON to round-trip "into `InMemoryStore`", which would need a JSON **importer the app never exposes** — a phantom code path, and the test written for it (test 31) asked only for decode-and-deep-equals with no store involved. The criterion is aligned to the test: **JSON export → decode → deep-equals the source DTO graph.** No import path is built, and none is claimed.

---

## C. Requirements Summary

**Inherited verbatim from spec:** SwiftUI + SwiftData, iOS only, entirely on-device, no accounts/auth/backend/sync/network, user-initiated JSON + CSV export via share sheet, storage abstraction that does not leak SwiftData types into feature code with neither CloudKit nor Supabase implemented, estimates visually distinguished and never presented as exact, no streak as primary metric, ≤1 week solo build at demo polish.

**Added by this plan (ontology and architecture changes not in the spec):**
- iOS 17.0 floor; zero third-party dependencies.
- Pure-Swift domain layer with no SwiftData import; DTO-based store protocol.
- Taper curve as a pure function; asymmetric anchor adjustment; standalone-first puff ontology.
- **`DayRecord` → `DaySummary` derivation.** The spec lists `DayRecord` as a stored core-domain entity aggregating PuffEntries/Sessions/Cravings. This plan does **not** store it. It is *derived on demand* by `SummaryCalculator` from the constituent records, as `DaySummary(actual, target, underTarget, containsEstimates, hasAnyEntries)`. Rationale: a stored aggregate must be invalidated whenever any constituent changes (including retroactive entry and undo), and stale aggregates are the most likely source of a Progress chart that disagrees with the Today screen. Cost: recomputation on each Progress render — trivial at 14 days.
- **`Baseline` folded into `UserProfileModel`.** The spec lists `Baseline` as a separate supporting entity with `(puffsPerDay, capturedAt)`. This plan stores those as fields on `UserProfileModel` alongside `taperMode`/`createdAt`, since exactly one baseline exists per user and a one-to-one relationship buys nothing. Consequence: baseline *history* is not retained; "Adjust baseline" overwrites. If baseline history is later wanted, it becomes a separate table — noted as a follow-up in the ADR.
- **`WeeklySummary.percentChange` is presented as an estimate**, not a bare integer (see R-9 in Acceptance Criteria).

**Five components** (all active, none deferred): Onboarding, Puff & Session Tracking, Craving Capture & Delay Intervention, Daily Reflection, Progress. Plus two cross-cutting concerns: Storage abstraction, Export.

---

## D. Acceptance Criteria

All spec criteria are inherited. Criteria marked **[NEW]** are extensions from this plan. Criteria marked **[FIX]** correct a defect in iteration 1. All are objectively verifiable unless marked **[SUBJ]**.

### Onboarding
- [ ] User can enter a numeric baseline; values outside `1...500` are rejected with an inline message *(spec + [NEW] bound)*
- [ ] **[NEW]** Estimate helper computes `timesPerDay × puffsPerTime` into the baseline field, which remains editable
- [ ] **[FIX]** Estimate helper inputs are bounded: `timesPerDay ∈ 1...50`, `puffsPerTime ∈ 1...50`, and the resulting product is clamped into the same `1...500` range the baseline field enforces. *(Iteration 2 bounded the baseline field but left the helper unbounded — 50 × 50 = 2500 was undefined behaviour on a path that writes straight into `anchorValue`.)*
- [ ] **[NEW]** Pace selector offers exactly Gentle/Steady/Faster → `r = 0.05 / 0.10 / 0.15`, Steady preselected
- [ ] **[NEW]** Each pace shows a 4-week preview equal to `round(B · (1−r)^4)`
- [ ] App generates an initial declining daily target from the baseline *(spec)*
- [ ] **[FIX]** `curveTarget(onboardingDay) == B` exactly — `anchorDate` **is** the onboarding day, so `daysSinceAnchor(day 0) == 0` by construction; the `max(0, …)` clamp is a defensive assertion, not the mechanism
- [ ] **[NEW]** Day 0's target equals the entered baseline exactly
- [ ] Completing onboarding lands in a usable tracking state with today's target set *(spec)*
- [ ] **[NEW]** Onboarding cannot be re-entered after completion; baseline is revisable via "Adjust baseline"
- [ ] **[FIX]** **"Adjust baseline" is an anchor writer and behaves as an onboarding redo:** it sets `anchorValue = Double(newB)`, `anchorDate = tomorrow`, `source = .onboarding`, leaves `weeklyReductionRate` unchanged, and **changes no already-rendered target for any day ≤ today**. It lives in Settings with no time gate.
- [ ] **[NEW]** Privacy screen displays the exact string *"Your data stays on your device unless you choose to export it."*

### Puff & Session Tracking
- [ ] `+1` logs one `PuffEntry` in a single tap with `isEstimate = false` *(spec)*
- [ ] `+5` logs a single `PuffEntry` with `count = 5, isEstimate = true` *(spec)*
- [ ] Retroactive entry persists with a user-chosen timestamp and `isEstimate = true` *(spec)*
- [ ] **[NEW]** Retroactive timestamps constrained to `[startOfToday, now]`; future times not selectable
- [ ] **[NEW]** Every puff-count display sourced from ≥1 estimated entry renders the `~` prefix and estimate glyph; a display with zero estimated entries renders neither
- [ ] User can start and end a session; start/end timestamps persist *(spec)*
- [ ] **[NEW]** At most one session open at a time; starting a second is impossible in the UI
- [ ] **[NEW]** A puff logged while a session is open has `session != nil`; with none open, `session == nil`
- [ ] **[FIX]** A session left open across local midnight is closed **lazily on the next launch or foreground** — not by a timer, which cannot fire if the process is terminated. Any session with `startedAt < startOfToday` and `endedAt == nil` is set to `endedAt = 23:59:59` of its **own start date** with `autoClosed = true`.
- [ ] **[FIX]** Puffs logged after midnight do **not** attach to a stale pre-midnight session; the effective current session is `nil` and such puffs are standalone. No record may have `puff.timestamp > session.endedAt`.
- [ ] Today's running count is visible against today's target *(spec)*
- [ ] **[NEW]** Undo available for the most recent puff entry for 5 seconds after logging

### Craving Capture & Delay Intervention
- [ ] Craving logged in one action from the Today screen *(spec)*
- [ ] Logging offers a delay timer *(spec)*
- [ ] **[NEW]** Duration presets exactly `{2, 5, 10, 15}` min; first-run default 5; subsequent default = last used, surviving relaunch
- [ ] On completion the app asks whether the craving passed *(spec)*
- [ ] Both `resisted` and `gaveIn` persist against the craving *(spec)*
- [ ] **[NEW]** Timer elapsed time computed from `startedAt` wall-clock; backgrounding for the full duration still completes it
- [ ] **[NEW]** Ending a timer early routes to the outcome prompt and does not itself record `gaveIn`
- [ ] **[NEW]** A craving dismissed without an outcome persists with `outcome == nil` and is excluded from "cravings delayed" counts
- [ ] "Gave in" carries no punitive framing *(spec)* — **verifiable form:** no red/orange system colour, no ✗/⚠ glyph, no copy containing "fail", "relapse", "lost", "broke", or "streak" **[SUBJ on tone, objective on the enumerated list]**

### Daily Reflection
- [ ] Reflection shows the day's actual count against the day's target *(spec)*
- [ ] User can confirm or adjust tomorrow's target *(spec)*
- [ ] Completing reflection persists tomorrow's `DailyTargetRecord` *(spec)*
- [ ] Tomorrow's tracking uses the target reflection produced *(spec)*
- [ ] **[FIX]** The reflection target field is pre-filled with `curveTarget(d+1)`. It is never pre-filled with today's actual count, and no code path reads `actualCount` into the prefill.
- [ ] **[FIX]** `TaperCurve.reflectionPrefill(for:plan:)` exists in `Domain/` as a named alias for `curveTarget`, and the reflection target field initialises **from that function and from no other source**; `grep -rn 'actualCount' Puffley/Features/Reflection` shows no assignment into the target field.
- [ ] **[FIX]** Reflection cannot submit `T < floorTarget`; the input control does not offer such values. `anchorValue` can never be set to `0.0` via reflection.
- [ ] **[ITERATION 3 — Option A, load-bearing]** **No reflection submission ever writes `anchorValue` or `anchorDate`, in any direction.** For every submitted `T` — below, equal to, or above `curveTarget(d+1)` — both fields compare **byte-identical** to their pre-submission values. This is the single criterion that replaces iteration 2's three directional rules.
- [ ] **[ITERATION 3]** A reflection submission records `source = .reflectionConfirm` when `T == curveTarget(d+1)` and `.reflectionOverride` otherwise. `.reflectionReanchor` and `.reflectionOverrideUp` no longer exist.
- [ ] **[ITERATION 3]** **An override applies to exactly one day.** After submitting any `T` for `d+1`, `resolveTarget(d+2) == curveTarget(d+2)` — the curve resumes on its original trajectory.
- [ ] **[NEW]** `anchorValue` is stored as `Double` and is never assigned from a rendered integer target except when that integer is direct user input to "Adjust baseline"
- [ ] **[ITERATION 3]** **Exactly two code paths write the anchor:** accepting the behavioural re-anchor offer, and "Adjust baseline". Both require an explicit user confirmation. No other path mutates plan state.
- [ ] **[FIX, iteration 3]** The behavioural re-anchor offer **changes no plan state when surfaced**. Plan state changes only after the user taps the affirmative action. Declining *and* ignoring both leave the plan untouched; an unanswered offer is never an implied yes.
- [ ] **[FIX]** **Trajectory criterion:** simulating 180 days of the user confirming the suggested target yields `resolveTarget(day 180) == curveTarget(day 180)` computed from the original anchor, for `B ∈ {20, 60, 200} × r ∈ {0.05, 0.10, 0.15}` (all 9 combinations)
- [ ] **[FIX]** **Decline criterion:** under that same 180-day confirm-every-day simulation, `target(day 84) < target(day 0)` strictly, for all 9 combinations. The target must actually go down under normal use.
- [ ] **[FIX]** The re-anchor offer fires on the behavioural condition — `actual > target` on ≥5 of the trailing **7 calendar days** (not the last 7 logged days) — and does **not** require the user to have opened reflection. Declining changes no plan state and dismisses the offer for the current reflection presentation. *(Reworded Phase 4 — see amendment A1 below. The binding property is that declining, and ignoring, never change plan state; durable cross-session 7-day suppression is deferred, not shipped.)*
- [ ] **[NEW]** Reflection is available once per calendar day and is skippable; skipping falls through to `curveTarget` for the next day
- [ ] **[NEW]** No historical `DailyTargetRecord` value changes when the anchor moves

### Progress
- [ ] Chart shows 7–14 days of puffs/day *(spec)*
- [ ] Actual line rendered against the declining target line/band *(spec)*
- [ ] Under-target days clearly marked *(spec)* — **[FIX] only days with `hasAnyEntries == true` may be marked.** A day with no entries of any kind is never marked under-target.
- [ ] **[FIX/NEW]** Days with `hasAnyEntries == false` render as a **gap** in the actual line — no point, no zero-marker, no connecting segment drawn through them — and are **excluded from both weekly totals**. "No data" and "no puffs" are distinct claims and must never be conflated *(R-3b, Principle 2)*.
- [ ] Estimated entries visually distinguished from exact *(spec)* — **verifiable form:** days containing estimated entries render a distinct point/hatch treatment and appear in the chart legend
- [ ] Weekly change summary displayed *(spec)* — **[FIX] verifiable form:** computed as `(thisWeekTotal − lastWeekTotal) / lastWeekTotal × 100` **over days with `hasAnyEntries == true` only** (unlogged days contribute nothing to either total — R-3b), rendered with **approximating language and the `EstimateBadge`** whenever either week contains an estimated entry — *"about 18% fewer than last week"*, never a bare precise integer (Principle 2). With `lastWeekTotal == 0` it reads *"No puffs logged last week"* — never `inf`, `NaN`, or a percentage. With <7 days of prior data it reads *"Not enough history yet"*, never 0% and never a fabricated figure.
- [ ] Secondary metric: average gap between sessions *(spec)*; **[NEW]** renders `"—"` plus *"Start a session to see this"* when fewer than 3 sessions exist in the window
- [ ] Secondary metric: cravings delayed this week *(spec)* — count of cravings with a completed timer and a non-nil outcome
- [ ] No streak is presented as the primary success metric *(spec)* — **verifiable form:** the string "streak" appears nowhere in the shipped UI; grep of `Features/` returns zero non-comment hits
- [ ] **[NEW]** Target line projected at most 14 days forward and never reaches 0
- [ ] **[NEW]** With <2 days of data the chart shows an empty state, not a degenerate one-point line

### Mascot *(iteration 3)*
Full criteria in **§E-M4**. Load-bearing subset, repeated here because these are the ones that can silently regress:
- [ ] `PuffleyMascot` never appears on `TodayView` or in the "I vaped" outcome path (grep, zero hits in both)
- [ ] Mascot state never derives from a single puff, a single day's count, or today's target crossing
- [ ] Mascot is hidden from VoiceOver, and every meaning it carries also appears as text
- [ ] No celebration iconography or idle motion anywhere (grep `confetti|sparkle|trophy|celebrat`, zero hits)

### Cross-cutting
- [ ] All data persists via SwiftData across launches *(spec)* — verified by cold-launch after force-quit
- [ ] App functions fully in Airplane Mode *(spec)*
- [ ] JSON and CSV export via share sheet *(spec)*
- [ ] **[NEW]** Exported JSON round-trips: re-importing into `InMemoryStore` reproduces every entity with identical field values
- [ ] **[NEW]** CSV is RFC-4180 quoted, UTF-8, ISO-8601 timestamps, opens in Numbers/Excel with correct column alignment
- [ ] **[NEW]** CSV carries an explicit `is_estimate` column
- [ ] Storage access is behind an abstraction not leaking SwiftData types into feature code *(spec)* — **verifiable form:** `grep -rn "import SwiftData" Puffley/Features Puffley/Domain Puffley/Export` returns **zero** matches; only `Puffley/Models` and `Puffley/Storage/SwiftData*` may import it
- [ ] **[NEW]** `grep -rn "@Model" Puffley/Features Puffley/Domain Puffley/Export` returns zero matches
- [ ] **[NEW]** Every `@Model` relationship is declared optional with a default value; no `@Attribute(.unique)` anywhere (CloudKit insulation — Risk 6)
- [ ] **[NEW]** `swift test` / `xcodebuild test` passes with zero failures; `TaperCurve` line coverage ≥90%
- [ ] **[NEW]** Zero third-party package dependencies in the resolved manifest
- [ ] **[NEW]** App builds and runs on an iOS 17.0 simulator

*(Removed in iteration 2: the "`Domain/` compiles as a separate target" criterion — see Changelog item 11.)*

---

## E. Implementation Steps

Paths absolute from repo root `/Users/oliver_stevenson/Documents/puffley`.

```
Puffley.xcodeproj
Puffley/
  PuffleyApp.swift
  Domain/                          # PURE SWIFT — no SwiftData, no SwiftUI
    TaperPlan.swift                # anchorValue: Double, anchorDate, weeklyReductionRate, floorTarget
    TaperCurve.swift               # curveTarget(on:plan:), applyReflection(...), reAnchorSuggestion(...)
    TaperPace.swift                # gentle/steady/faster -> rate, 4-week preview
    PuffRecord.swift               # DTO: id, timestamp, count, isEstimate, sessionID?
    SessionRecord.swift            # DTO: id, startedAt, endedAt?, autoClosed
    CravingRecord.swift            # DTO: id, timestamp, intensity?, delay, outcome?
    CravingOutcome.swift           # enum resisted / gaveIn
    DelayDuration.swift            # enum 2/5/10/15
    DailyTargetRecordDTO.swift     # date, value, source enum
                                   #   .onboarding | .reflectionConfirm
                                   #   | .reflectionConfirm | .reflectionOverride
                                   #   | .behaviouralReanchor | .curveMaterialised
    ReflectionRecordDTO.swift
    DaySummary.swift               # derived: actual, target, underTarget, containsEstimates
    WeeklySummary.swift            # percentChange (+ isEstimate), avgSessionGap, cravingsDelayed
    SummaryCalculator.swift        # pure aggregation over DTOs
  Storage/
    PuffleyStore.swift             # protocol — DTOs only in/out
    SwiftDataStore.swift           # the only conforming type shipped
    InMemoryStore.swift            # tests + SwiftUI previews
    ModelMapping.swift             # @Model <-> DTO, both directions
  Models/                          # @Model classes; imported ONLY by Storage/
    UserProfileModel.swift         # includes folded-in baseline fields
    TaperPlanModel.swift
    DailyTargetModel.swift
    PuffEntryModel.swift
    VapeSessionModel.swift
    CravingModel.swift
    ReflectionModel.swift
  Features/
    Onboarding/{OnboardingFlowView,PrivacyStepView,BaselineStepView,PaceStepView,OnboardingViewModel}.swift
    Tracking/{TodayView,PuffButtonsView,RetroactiveEntrySheet,SessionControlView,TodayViewModel}.swift
    Reflection/{ReflectionView,TargetAdjustView,LargeDropConfirmView,ReAnchorPromptView,ReflectionViewModel}.swift
    Progress/{ProgressView,TrendChartView,WeeklyChangeCard,SecondaryMetricsView,ProgressViewModel}.swift
    Cravings/{CravingLogButton,DelayTimerView,DelayTimerEngine,OutcomePromptView,CravingViewModel}.swift
    Settings/{SettingsView,AdjustBaselineView,ExportSection}.swift
  Export/
    ExportBundle.swift             # Codable, mirrors DTOs
    JSONExporter.swift
    CSVExporter.swift
    ShareSheet.swift               # UIActivityViewController wrapper
  DesignSystem/
    Theme.swift                    # colour tokens — no punitive red in any outcome path
    Typography.swift               # SF Pro Rounded / Text scale, Dynamic Type mapped
    Spacing.swift                  # space1…space9, radiusXS…radiusFull
    EstimateBadge.swift            # the single ~ / glyph treatment, used everywhere
    Buttons/{PrimaryButton,SecondaryButton,TertiaryButton,LogButton}.swift
    Cards/{BaseCard,StatTile,OptionRow,SpeechBubble}.swift
    Mascot/
      PuffleyMascot.swift          # reusable component; .accessibilityHidden(true)
      PuffleyMascotState.swift     # enum: neutral | attentive | settled | resting
    ComponentGallery.swift         # #Preview-only catalogue of every component/state
  Resources/
    Assets.xcassets/
      Mascot/{MascotNeutral,MascotAttentive,MascotSettled,MascotResting}.imageset
PuffleyTests/
  TaperCurveTests.swift
  TaperTrajectoryTests.swift       # [NEW] multi-day simulation, not single-step
  ReflectionAdjustmentTests.swift
  SummaryCalculatorTests.swift
  ExportRoundTripTests.swift
  StoreContractTests.swift         # runs against InMemoryStore AND SwiftDataStore
```

**Step order (revised — Reflection now precedes Cravings; see Changelog item 6):** 1, 2, 3, **Reflection**, **Progress**, **Cravings**, Export, Polish. This aligns the build order with the documented cut order in Risk 3 ("never cut: taper curve, reflection loop, estimate distinction"), which iteration 1 contradicted by scheduling the cuttable Cravings feature ahead of the uncuttable Reflection loop.

## E-bis. Phased delivery — Phases 1–3 defined *(iteration 3)*

**Reconciliation note, stated because it is a real change:** the three requested phases are UI-ordered, while iteration 2's steps 1–3 were engineering-ordered (pure domain → store → vertical slice). They are not the same decomposition. Phase 2 ("plan preview") and Phase 3 ("daily count and target") both *require* the taper curve and a persistence layer, so I have placed the pure-domain taper math inside Phase 1 and the store inside Phase 2 rather than dropping them. **This is an addition to the phase contents as specified** — flagged, not silent. The scope conclusion is unchanged: **Phases 1–3 are achievable solo in ~one week; all eight steps are not.**

---

### Phase 1 — Design foundation

**Deliverables**
- Xcode project (iOS 17.0, iPhone, portrait, single target, zero third-party deps)
- Design tokens: colour, typography, spacing, radius — transcribed from `docs/ui-spec.md` §1–4
- Reusable components: `PrimaryButton`, `SecondaryButton`, `TertiaryButton`, `LogButton`, `BaseCard`, `StatTile`, `OptionRow`, `SpeechBubble`, `EstimateBadge`
- Tab structure: Today · Progress · Settings, with placeholder destinations
- **Mascot assets + `PuffleyMascot` component + `PuffleyMascotState` enum** (full task in §E-M below)
- Component gallery with SwiftUI previews covering every component in every state
- **[added]** Pure `Domain/` layer + taper math: `TaperPlan`, `TaperCurve`, `TaperPace`, all DTOs

**Files / modules**
`Puffley/DesignSystem/**`, `Puffley/Resources/Assets.xcassets/Mascot/**`, `Puffley/Domain/**`, `PuffleyTests/TaperCurveTests.swift`, `TaperTrajectoryTests.swift`, `ReflectionAdjustmentTests.swift`

**Visual checkpoint** — `ComponentGallery` preview renders: every button style in default/pressed/disabled; all four mascot states side by side at consistent scale on `canvas`; `EstimateBadge` in both exact and estimated form; all card styles. Nothing is wired to data.

**Tests required** — tests 1–19, 21–25a (taper curve, trajectory, reflection adjustment). All 9 baseline×rate trajectory combinations green. `Domain/` contains zero `import SwiftData` and zero `import SwiftUI` (grep, zero hits).

**Commit checkpoint** — `feat: design foundation, mascot component, and pure taper domain`

---

### Phase 2 — Onboarding

**Deliverables**
- Three onboarding screens: Privacy → Baseline → Pace
- Baseline input with the guided estimator (`timesPerDay × puffsPerTime`), both inputs bounded, result clamped 1–500
- Taper preset selection (Gentle / Steady / Faster), Steady preselected
- Plan preview card: "In 4 weeks, about N a day" — live on selection
- **[added]** `Models/`, `PuffleyStore`, `SwiftDataStore`, `InMemoryStore`, `ModelMapping`
- Local persistence of `UserProfileModel` + `TaperPlanModel`
- Onboarding tests

**Files / modules**
`Puffley/Features/Onboarding/**`, `Puffley/Models/**`, `Puffley/Storage/**`, `PuffleyTests/StoreContractTests.swift`, `OnboardingTests.swift`

**Visual checkpoint** — fresh install runs the three screens end to end; mascot `neutral` on Privacy and Baseline, `settled` on completion; preview number updates as presets change; progress bar advances 1/3 → 3/3.

**Tests required** — tests 33–34 (store contract, both conformances); new onboarding tests: estimator product and clamping, preset→rate mapping, 4-week preview arithmetic `round(B(1−r)^4)`, `anchorDate == onboardingDay`, and **day-0 target == B exactly** (test 2). `import SwiftData` confined to `Models/`, `Storage/SwiftDataStore.swift`, `ModelMapping.swift`; every `@Model` relationship optional with a default, no unique constraints.

**Commit checkpoint** — `feat: onboarding flow with baseline capture and taper plan persistence`

---

### Phase 3 — Core daily experience *(demo floor)*

**Deliverables**
- `TodayView`: hero count, target, greeting
- Puff logging: `+1` and `+5`, one tap, no confirmation, haptic on commit
- **Undo** — reverses the last entry within the session
- Retroactive entry sheet (`isEstimate = true`)
- Daily count vs today's target, resolved via `resolveTarget`
- Local persistence across cold launch
- Four explicit states: **empty** (no entries today), **normal**, **near-limit** (≥80% of target), **over-limit**
- Explicitly **not** in this phase: reflection, progress charts, cravings, export, sessions UI, AI, payments, widgets, shortcuts

**Files / modules**
`Puffley/Features/Tracking/**`, `PuffleyTests/TrackingTests.swift`

**Visual checkpoint** — fresh install → onboard → log puffs → force-quit → relaunch → count and target intact. All four states screenshotted. Over-limit shows `outcomeOver` colour and one neutral line of copy; **no mascot, no banner, no red**.

**Tests required** — `+1`/`+5` write correct `count` and `isEstimate`; two rapid taps register two puffs; undo restores the prior count and removes the record; retroactive entry lands on the correct date; `resolveTarget(today)` matches the curve; near-limit threshold fires at ≥80% and not at 79%.

**Commit checkpoint** — `feat: today screen with puff logging, undo, and target states`

---

**This is the demo floor.** If the week runs out at the end of Phase 3, there is a real, coherent product: a user can onboard, get a personalised taper target, and log against it with data that survives relaunch.

---

## E-M. Mascot asset production task *(Phase 1, iteration 3)*

**Source:** `design-references/mascot.png` — approved four-state sheet, 2×2 grid.
**Mapping:** top-left → `MascotNeutral` · top-right → `MascotAttentive` · bottom-left → `MascotSettled` · bottom-right → `MascotResting`.

### M1 — Asset preparation
- [ ] Slice each of the four states from the sheet into its own file
- [ ] **Remove the dark sheet background entirely** — export with true alpha transparency, no matte, no residual dark fringe on the outline
- [ ] **Remove the cool-blue glow and ground shadow** beneath each state. They are a presentation artefact of the sheet and clash with the warm `canvas` (`#FAF8F5`) and teal palette. If a ground shadow is wanted, it is re-added in SwiftUI against theme tokens, not baked into the asset.
- [ ] **Normalise scale and alignment across all four.** Same nominal cloud width, same baseline, same optical centre. `resting` is wider and lower in the source sheet — it must not appear to jump or resize when cross-fading from `neutral`. Verify by stacking all four at 50% opacity: the silhouettes should register.
- [ ] Trim to a consistent bounding box with identical padding on all four
- [ ] Export `@1x`, `@2x`, `@3x` PNG with alpha. Canonical `@1x` ≈ 120×96pt (the largest on-screen use, onboarding)
- [ ] Add to `Assets.xcassets/Mascot/` as four imagesets named exactly `MascotNeutral`, `MascotAttentive`, `MascotSettled`, `MascotResting`
- [ ] Mark each imageset **"Preserve Vector Data"** off, **"Render As" = Original Image** (never template — the mascot is not tintable)

### M2 — Component
```swift
enum PuffleyMascotState { case neutral, attentive, settled, resting }
struct PuffleyMascot: View   // size:, state:  — cross-fade 300ms on state change
```
- [ ] `PuffleyMascot` is the **only** call site that references a mascot asset name. `grep -rn "MascotNeutral\|MascotAttentive\|MascotSettled\|MascotResting" Puffley/Features` returns zero hits.
- [ ] `.accessibilityHidden(true)` applied inside the component so no caller can forget it
- [ ] State changes cross-fade over ~300ms. **No other animation** — no idle loop, no bounce, no scale, no rotation. The only exception is the delay-timer breathing loop, which is applied by the *timer view* as a slow opacity/scale oscillation on `attentive`, not baked into the asset.

### M3 — Behavioural binding
| State | Used when |
|---|---|
| `neutral` | Onboarding steps; ordinary static screens |
| `attentive` | Craving flow; delay-timer entry |
| `settled` | Onboarding completed; reflection completed; improving 7-day trend |
| `resting` | Breathing timer; calm evening states |

### M4 — Acceptance criteria
- [ ] All four assets present, transparent, no dark background, no blue glow
- [ ] Silhouettes register when stacked — no visible jump on cross-fade between any pair
- [ ] `PuffleyMascot` hidden from VoiceOver; every meaning it carries also present as text on the same screen
- [ ] **Never rendered on `TodayView`**, in any state — grep `PuffleyMascot` in `Features/Tracking/` returns zero hits
- [ ] **Never rendered in the "I vaped" outcome path** — grep in the outcome-prompt view returns zero hits for the gave-in branch
- [ ] Mascot state never derives from a single puff, a single day's count, or today's target crossing. `settled` derives **only** from the 7-day trend or a completed flow.
- [ ] No hearts, confetti, sparkles, trophies, bounce, idle motion, or celebration loops anywhere in the codebase — grep `confetti|sparkle|trophy|celebrat` returns zero hits
- [ ] No mascot animation of any kind on a screen where puff logging is possible

### M5 — Known integration risk
The mascot is near-white on a warm off-white canvas; **all contrast rests on its dark outline.** Verify on device at 120pt and at the smallest use (72pt) before Phase 2. If it disappears into the background, the remedy is a subtle theme-token ground shadow added in SwiftUI (M1), **not** re-baking the blue glow.

---

## E-ter. Steps 4–8 *(unchanged from iteration 2, retained for sequencing)*

### Step 4 — Daily Reflection + anchor logic wiring *(moved ahead of Cravings)*
Reflection screen with curve prefill; wire `TaperCurve.applyReflection` through the store; the "changes tomorrow only" affordance; behavioural re-anchor prompt with its consent gate. *(No large-drop confirmation — removed with Option C in iteration 3.)*
**Acceptance:** all Reflection criteria pass. **The loop is closed** — tomorrow's Today screen shows the target Reflection produced, and confirming the suggestion leaves plan state unchanged.

### Step 5 — Progress + Swift Charts
Trend chart, target band, under-target markers, estimate distinction, weekly change card (with approximating language, `EstimateBadge`, and the zero-denominator state), two secondary metrics, empty states.
**Acceptance:** all Progress criteria pass; `grep -ri streak Puffley/Features` returns zero non-comment hits.

### Step 6 — Cravings + delay timer
Craving log button, duration picker, wall-clock timer engine, local notification, outcome prompt, neutral gave-in path.
**Acceptance:** all Craving criteria pass, including the background-for-full-duration case.

### Step 7 — Export
`ExportBundle`, JSON + CSV exporters, share sheet in Settings, round-trip test.
**Acceptance:** all Export criteria pass; both files open correctly on-device.

### Step 8 — Polish + sessions completeness + full-loop rehearsal
Session start/end UI and midnight auto-close, undo, transitions, Airplane Mode pass, seeded 14-day demo dataset.
**Acceptance:** every criterion in section D checked; full loop rehearsed end-to-end offline.

*Sequencing note:* sessions are deferred to step 8 because R-3 makes them optional. Cravings now sit at step 6 — after the taper loop is complete and demoable — so that the documented cut order and the build order finally agree.

---

## F. Risks and Mitigations

| # | Risk | Mitigation (concrete) |
|---|------|----------------------|
| 1 | **Taper math wrong or untestable**, making Progress unfalsifiable | Curve is a pure function in `Domain/`, no I/O, no `Date()` inside (dates are parameters). Step 1 builds it *before* any UI. ≥90% line coverage. Explicit fixture table of `(B, r, d) → expected`. **[FIX] Plus multi-day trajectory tests**: iteration 1's 17 single-step criteria all passed against a curve that froze permanently on day 26. Single-step transition tests are structurally blind to absorbing fixed points; trajectory tests are now mandatory for any change to `TaperCurve`. |
| 2 | **DTO mapping boilerplate eats the week** | Only 7 entities, all flat. Written once in step 2 and frozen. If it slips past ~half a day, fall back to a narrower protocol exposing DTOs for the four read paths feature code needs, keeping writes as store methods. Abstraction preserved either way. |
| 3 | **Scope creep past the one-week envelope** | Step 3 is a hard demo floor; steps 4–7 individually shippable. Cut order: sessions UI → secondary metrics → CSV (keep JSON) → retroactive entry → **cravings delay timer**. Never cut: taper curve, reflection loop, estimate distinction. **Build order now matches this cut order.** |
| 4 | **Self-reported baseline is badly low**, so day-1 targets are unreachable and the app reads as punishing | `isEstimate = true` on the baseline; **"Adjust baseline" available permanently from Settings with no time gate** (per R-2a — the earlier "first 7 days" scoping is withdrawn); day 0 target equals baseline exactly. **[FIX] The safety valve is the behavioural re-anchor offer**: it fires when `actual > target` on ≥5 of the trailing 7 days, using logged data only. Iteration 1 claimed the ≥3-upward-override prompt caught this "automatically", which was false — reflection is skippable, and a struggling user's characteristic behaviour is to *stop opening reflection*, so an override-count trigger can never fire for exactly the user it exists to protect. **[FIX, iteration 3] The trigger requires only *logging*, not opening reflection — and it requires explicit consent before anything changes.** The trigger decides whether to *ask*; it never writes plan state. Accepting moves the anchor; declining and ignoring both leave the plan untouched, and an unanswered offer is never treated as agreement (test 22). **Residual, stated plainly:** an unlogged day has `actual = 0`, which never exceeds target, so a user who stops logging entirely is still invisible to this trigger. It is strictly better than iteration 1's override-count trigger, but it is not a complete safety net and this plan does not claim it is. |
| 5 | **Asymptotic curve reads as "I'll never finish"** | No end date, no countdown, no days-remaining. Target line projects ≤14 days. Final Step card appears only when raw target drops below 1 for 3 consecutive days, and offers a genuine 0 option. |
| 6 | **SwiftData schema churn mid-build**; later CloudKit adoption blocked at the schema level | Single schema version for the MVP; no migration path shipped; schema change ⇒ delete-and-reinstall (documented in README). Freeze `Models/` at end of step 2. **[NEW] Real CloudKit insulation, adopted from day one because it is free at greenfield and expensive to retrofit: every `@Model` relationship is optional with a default value, and no `@Attribute(.unique)` constraints anywhere.** CloudKit's mirroring rejects non-optional relationships and unique constraints outright — this, not the DTO protocol, is what actually keeps the door open. Enforced as a step-2 acceptance criterion. |
| 7 | **Timer inaccurate across backgrounding** | Elapsed time always `now − startedAt` wall-clock, never accumulated ticks. Notification scheduled at start, cancelled on early end. Explicit background test. |
| 8 | **Non-punitive framing degrades under time pressure** | Greppable rules, not taste: banned-token list (`fail`, `relapse`, `lost`, `broke`, `streak`, and `@Model` outside `Models/`), no red/orange in any outcome path, checked in step 8 as a grep. |
| 9 | **Estimate distinction lost in aggregation** | `DaySummary.containsEstimates` computed in the domain layer and carried through every display path and the CSV `is_estimate` column. `EstimateBadge` is the single rendering site. **[FIX] Extended to `WeeklySummary.percentChange`**, which is now flagged as an estimate and rendered with approximating language — a bare precise integer derived from two weeks of estimated data violates Principle 2. |
| 10 | **"Am I vaping less?" unanswerable in week 1** | Explicit `"Not enough history yet"` rather than a misleading 0% or extrapolation. Seeded 14-day demo dataset behind a debug flag. |
| 11 | **[NEW] Reflection prefill silently destabilises the taper** | Prefill is `curveTarget(d+1)` and this is an acceptance criterion, not an implementation detail. A unit test asserts no code path reads `actualCount` into the prefill. Rationale is recorded in R-1c with simulation results so a future change cannot be made casually. |
| 12 | **[RETIRED — iteration 3] Option C's downward ratchet compounds** | **Eliminated, not mitigated.** Option A was adopted; reflection no longer writes the anchor, so there is no ratchet in either direction. The three mitigations this risk required are gone with it: the large-drop confirmation is deleted, curve prefill is demoted to a UX default, and `floorTarget` now serves only its original display purpose. |
| 13 | **[NEW, iteration 3] A user durably ahead of plan is not automatically rewarded** | Accepted cost of Option A. The curve keeps its original pace until the user explicitly re-anchors via "Adjust baseline", which is permanently available in Settings. A symmetric "you're ahead — want a faster pace?" offer is recorded as an ADR follow-up and deliberately excluded from MVP scope to hold implementation risk down. Rehearsed at step 8 (pass/fail criterion below). |

---

## G. Verification Steps

### Unit tests — taper curve (`TaperCurveTests.swift`)
1. **Day 0 identity:** `curveTarget(anchorDate) == round(anchorValue)` for `B ∈ {5, 20, 60, 200}` at every rate.
2. **[FIX] Onboarding-day identity:** `curveTarget(onboardingDay) == B`, asserting the `max(0, …)` clamp. Without it, B=60/r=0.10 → 61 and B=200 → 203.
3. **Monotonic non-increase:** for 400 consecutive days, `target(d+1) ≤ target(d)` at each `r ∈ {0.05, 0.10, 0.15}`.
4. **Half-life fixture:** `B=60, r=0.10, d=46` → raw ≈ 30.0 (±0.5).
5. **Known-value table:** `(B=60, r=0.10)` at d = 0, 7, 28, 84, 182 → 60, 54, 39, 17, 4.
6. **Floor clamping:** for large `d`, `target == floorTarget`; never below, never negative, never 0 while `floorTarget == 1`.
7. **Final-step trigger:** the first day `rawTarget < 1.0` is identified exactly; the card fires only after 3 consecutive such days.
8. **Rounding boundary:** raw = 2.5 → 3 (half-up); raw = 2.4999 → 2.
9. **DST / timezone:** an anchor spanning a DST transition yields correct whole-day counts (calendar days, not 86400s arithmetic).
10. **Purity:** identical inputs → identical outputs; no `Date()` captured internally.

### Unit tests — taper trajectory (`TaperTrajectoryTests.swift`) — **[NEW FILE]**
11. **[FIX] Confirm-every-day fidelity:** simulate 180 days of the user confirming the suggested target. Assert `resolveTarget(180) == curveTarget(180)` computed from the original anchor, for all 9 combinations of `B ∈ {20,60,200} × r ∈ {0.05,0.10,0.15}`. *(Verified: the strict boundary passes all 9; the inclusive boundary fails 8 of 9, including three that never move from baseline at all.)*
12. **[FIX] Decline assertion:** under the same simulation, `target(84) < target(0)` strictly, all 9 combinations.
13. **[ITERATION 3] Universal no-op assertion:** after **any** reflection submission — `T < c`, `T == c`, `T > c`, and boundary values `floorTarget` and `c ± 1` — `plan.anchorValue` and `plan.anchorDate` compare equal to their pre-submission values. *(Generalised from iteration 2's confirm-only assertion: under Option A the property holds for every direction, so the test asserts the invariant rather than one case of it.)*
14. **Anti-freeze regression:** assert there exists no day `d < 180` after which the confirm-every-day target is constant for 30 consecutive days.
15. **[ITERATION 3 — REPURPOSED] Prefill independence:** with actual counts drawn at cv ∈ {0.10, 0.30} and the user always accepting the prefill, day-84 target equals the intended curve value **for both prefill sources** — `curveTarget` and `actualCount`. Under Option A the trajectory must be identical either way, because neither can touch plan state. *(Iteration 2's version claimed to fail if prefill changed to actual count; both reviewers showed it could not, since the domain test cannot observe a view-model choice. Option A resolves this by making the property true rather than by testing it: prefill is now provably incapable of affecting the plan. The test asserts that independence directly.)*

### Unit tests — reflection adjustment (`ReflectionAdjustmentTests.swift`)
16. **[ITERATION 3 — INVERTED]** Strictly-downward adjustment does **not** move the anchor; records `.reflectionOverride`. *(Iteration 2 asserted the opposite. Under Option A a downward move is an override like any other.)*
17. **[INVERTED in iteration 1→2, retained]** Equal-to-curve adjustment does not move the anchor; `source == .reflectionConfirm`.
18. Upward adjustment leaves `anchorValue`/`anchorDate` unchanged; records `.reflectionOverride`.
19. **[GENERALISED]** **Any** override affects exactly one day, in both directions: after submitting `T` for `d+1`, `resolveTarget(d+2) == curveTarget(d+2)`. Assert for `T = c − 5`, `T = c + 5`, and `T = floorTarget`.
20. **[REMOVED — iteration 3]** *Large-drop confirmation.* The feature is deleted with Option C; there is nothing to test. Its slot is left numbered so review history stays traceable.
21. **[FIX] Behavioural re-anchor trigger:** fires when `actual > target` on ≥5 of the trailing 7 **calendar** days; does not fire at 4; **detection** occurs without any reflection having been opened.
22. **[FIX, iteration 3] Consent gate:** surfacing the offer mutates **no** plan state. Assert three outcomes independently — accepted → anchor moves to `median7(actual)` with `anchorDate = tomorrow`; declined → no mutation, offer dismissed for the presentation (amendment A1); **ignored/dismissed → no mutation** (an unanswered offer is never an implied yes). This is the test that enforces "consent before any plan change".
23. Historical `DailyTargetRecord` values unchanged after an anchor move.
24. **[REMOVED — iteration 3]** *Ratchet-down accumulation.* This test asserted that five consecutive downward adjustments **compound** — the defining behaviour of Option C. Under Option A they must **not** compound; the inverse property is covered by tests 16 and 19. Slot left numbered.
25. `anchorValue` is never assigned a value produced by `roundHalfUp` — only by direct user input to "Adjust baseline", or `median7(actual)` on an accepted offer.
25a. **[ITERATION 3] Legal anchor writers are exactly two**, and no other code path mutates `anchorValue`/`anchorDate`: (i) accepting the behavioural re-anchor offer → `median7(actual)`, `anchorDate = tomorrow`; (ii) `onAdjustBaseline(newB)` → `Double(newB)`, `anchorDate = tomorrow`, `source = .onboarding`, `weeklyReductionRate` unchanged. Assert `onAdjustBaseline` leaves `weeklyReductionRate` untouched and changes no `resolveTarget(x)` for any `x ≤ today`. Assert exhaustively that **no reflection path appears in this list**. *(Iteration 2 had three writers; removing reflection is the substance of the Option A change.)*

### Unit tests — summaries and export
26. `SummaryCalculator` weekly percent change over fixture data; `<7` prior days → `.insufficientHistory`; **[FIX] `lastWeekTotal == 0` → `.noPriorData`, never `inf`/`NaN`**; result carries `isEstimate` true iff either week contains an estimated entry.
27. `avgSessionGap` with 0, 1, 2, 3+ sessions → `nil, nil, nil, value`.
28. `cravingsDelayed` excludes cravings with `outcome == nil`.
29. `DaySummary.containsEstimates` true iff ≥1 constituent entry has `isEstimate`.
29a. **[FIX] Unlogged ≠ zero-puff.** `hasAnyEntries` is false iff the day has no puffs, sessions **and** cravings. Assert a no-entry day: (i) is not marked under-target even when `target > 0`; (ii) is excluded from both weekly totals; (iii) is distinguishable from a genuine zero-puff day where the user logged a session or craving but no puffs. Fixture: a 14-day window with 4 unlogged days must produce the same weekly percent change as the equivalent 10-day window, **not** a figure deflated by four fabricated zeros.
30. `DaySummary` is recomputed, not cached: mutating a constituent `PuffEntry` and re-deriving yields the updated value.
31. JSON export → decode → deep-equals the source DTO graph.
32. CSV: embedded commas/quotes/newlines escaped; `is_estimate` column present and correct.

### Contract tests — storage (`StoreContractTests.swift`)
33. One suite parameterised over `InMemoryStore` and `SwiftDataStore`: CRUD per entity, relationship integrity, date-range queries.
34. Persistence across container teardown/rebuild for `SwiftDataStore`.

### Static / structural checks (run in step 8)
35. `grep -rn "import SwiftData" Puffley/Features Puffley/Domain Puffley/Export` → zero matches.
36. `grep -rn "@Model" Puffley/Features Puffley/Domain Puffley/Export` → zero matches.
37. `grep -rin "streak" Puffley/Features` → zero non-comment matches.
38. Banned-word grep over user-facing strings: `fail|relapse|lost|broke`.
39. Resolved dependency list is empty.
40. **[NEW]** Every `@Model` relationship declaration is optional with a default; no `@Attribute(.unique)` in `Models/`.

### Unit tests — delay timer (`DelayTimerTests.swift`) — **[NEW FILE, iteration 3]**

*Closes the gap where Risk 7 promised "an explicit background test" that no numbered test provided. `DelayTimerEngine` must be a pure function of `(startedAt, duration, now)` so these run without a live clock.*

41. **[FIX] Backgrounded for the full duration:** with `startedAt = T0` and `duration = 5min`, evaluating at `now = T0 + 6min` reports **complete** — the timer is derived from wall-clock, never from accumulated ticks. Simulates the process being suspended or terminated for the entire interval.
42. **Backgrounded across a partial interval:** evaluating at `T0 + 2min` reports 3 minutes remaining, regardless of how many tick events fired.
43. **Clock-change resilience:** a system clock jump forward during the interval does not report a negative remainder; a jump backward does not extend the timer beyond `startedAt + duration`.
44. **Early end:** ending at `T0 + 1min` routes to the outcome prompt and records **no** `gaveIn` by itself; the scheduled completion notification is cancelled.

### Manual / device verification
- **Onboarding:** fresh install → three screens → Today shows a target == entered baseline (not baseline+1).
- **Tracking:** `+1`, `+5`, retroactive; force-quit; relaunch; counts and badges intact.
- **Reflection *(iteration 3)*:** confirm the suggested target for three consecutive simulated days → the target visibly declines each day and the plan is unchanged. Adjust **down** → tomorrow shows the lower number, **the day after returns to the curve**. Adjust **up** → same, symmetric. Inspect `TaperPlan` after each: `anchorValue`/`anchorDate` must be unchanged in every case. No confirmation sheet should ever appear.
- **Anchor changes:** accept a re-anchor offer → plan changes only after the affirmative tap; dismiss one → plan unchanged. Adjust baseline from Settings → future targets move, **no already-rendered day changes**.
- **Cravings:** start a 5-min timer, background 6 minutes, return → complete, outcome prompt; choose "gave in" → inspect for red/✗/loss language.
- **Progress:** with the seeded 14-day dataset, chart renders actual vs target, under-target days marked, estimate legend present, weekly change reads as *"about N% fewer"* with the estimate badge and matches a hand-computed figure.
- **Export:** share JSON and CSV to Files; open CSV in Numbers; confirm columns and `is_estimate`.
- **Offline:** Airplane Mode on, full loop exercised end-to-end.

---

## H. ADR — Architecture Decision Record

### ADR-001: Geometric taper curve with an immutable anchor and day-only overrides

**Status:** Accepted (user-directed, iteration 3)
**Date:** 2026-07-20
**Supersedes:** the iteration-1 inclusive-boundary formulation, and the iteration-2 asymmetric anchor (Option C)

#### Decision

Adopt a **geometric (proportional) daily-smoothed taper curve**, `target(d) = max(floor, roundHalfUp(anchorValue × (1−r)^(daysSinceAnchor/7)))`, with `anchorDate` set to the onboarding day, `daysSinceAnchor` clamped at `max(0, …)` as a defensive assertion, and `anchorValue` held in the continuous domain.

Couple it to **Option A — an immutable anchor with day-only overrides**:
- A reflection submission **never** writes `anchorValue` or `anchorDate`, in any direction.
- Any submitted `T` applies to `d+1` only; `d+2` returns to the curve.
- `source = .reflectionConfirm` when `T == curveTarget(d+1)`, `.reflectionOverride` otherwise.

**Exactly two paths move the anchor**, both requiring explicit user consent: accepting the behavioural re-anchor offer, and "Adjust baseline" in Settings. The behavioural trigger fires on `actual > target` for ≥5 of the trailing 7 calendar days and **only decides whether to ask** — it never writes plan state, and an ignored offer is never an implied yes.

Reflection pre-fills `curveTarget(d+1)`, retained as a UX default rather than a correctness requirement.

#### Drivers

- **D1 — ≤1 week solo build.** Rules out multi-day baseline observation and precomputed target schedules.
- **D2 — Taper correctness is load-bearing and demo-visible.** The curve is the only real algorithm; Progress is unfalsifiable if it is wrong.
- **D3 — Domain purity for export, testability, and portability.** The curve must be a pure function to be exhaustively testable.

#### Alternatives considered

| Alternative | Disposition |
|---|---|
| **Linear decrement** (`B − k·d/7`) | Rejected — **structurally incompatible with a user-adjustable anchor.** Re-anchoring 60→30 at k=6/wk silently doubles proportional pace from 10%/wk to 20%/wk at the user's most fragile moment. Since reflection-driven re-anchoring is load-bearing (spec R5), linear cannot be correct here. Secondary objection: escalating proportional severity. |
| **User-chosen end date** | Rejected — this is quit-by-date mode, explicitly a spec Non-Goal, and it manufactures a visible failure deadline that R7 rejected. |
| **Inclusive boundary `T <= c` with integer anchor** *(iteration 1)* | Rejected — creates an absorbing fixed point. Confirming the suggested target (the modal user action) re-anchors to the rounded integer; once `anchorValue × (1 − (1−r)^(1/7)) ≤ 0.5` the target never changes again. Verified: on Gentle, any baseline below 68 never moves at all for the life of the app, while onboarding promises a specific reduction. |
| **Reflection Option C** (asymmetric anchor: ratchet down freely, up by consent) | **Rejected in iteration 3** after being selected in iterations 1–2. It was the source of every defect this plan found — the absorbing fixed point (S1), the noise ratchet (S2), and the retroactive history rewrite (S8) all required a routine daily submission to mutate durable plan state. Its advantage — automatic compounding of success — is itself a hidden state change, which the user's stated priorities rank below predictability. Rejected on the merits, not merely superseded. |
| **Reflection Option B** (re-anchor on every adjustment) | Rejected — fatal upward ratchet unmitigated; mitigated (clamped downward-only) it degenerates into a more aggressive Option C with no consent step. |
| **Symmetric "you're ahead — lock it in?" offer** | **Deferred, not rejected.** It would close Option A's one real gap (a thriving user's progress does not compound automatically). Excluded from MVP because it is a second consent-gated flow against a ≤1-week envelope, and "Adjust baseline" already provides an explicit path. Recorded as follow-up 3. |
| **Architect's "behavioural leash"** `max(curve, round(median7(actual)·(1−r)))` | Rejected on the Critic's grounds, **independently verified**: (a) taking the max destroys the ratchet-down — a user well ahead of plan can never receive a lower target than the curve; (b) **[REWORDED, iteration 3]** it allows the target to rise **without consent**. The bare "allows the target to rise" objection was never discriminating, because the accepted behavioural re-anchor offer also raises the target — it sets `anchorValue = median7(actual)`, which fires precisely when actual has been exceeding target. The real and decisive distinction is **consent**: the leash would move the plan silently as a side effect of computation, whereas every accepted path in this plan requires the user to agree first. The problem it was aimed at — a struggling user stranded by an unreachable target — is instead solved by the behavioural re-anchor *offer*, which is consent-gated and cannot silently move the plan. |
| **Prefill reflection with today's actual count** | Rejected — makes the loop unstable. Verified at B=60, r=0.10, 84 days, 200 seeds: median day-84 target 1–3 against an intended 17, i.e. collapse toward abstinence enforcement, which R1 rejected. *(Our simulation and the Critic's disagree on the failure sign at low noise — collapse versus freezing high. That the sign is model-dependent is itself an argument against shipping it.)* |
| **Storing `DayRecord` as an aggregate** (as the spec ontology implies) | Rejected — a stored aggregate needs invalidation on every retroactive entry and undo; stale aggregates would let Progress disagree with Today. Derived on demand instead; recomputation over 14 days is trivial. |

#### Why chosen

Geometric decline is the only curve family under which **re-anchoring is well-defined at any value**, because the rate is scale-invariant. This is structural, not a preference, and it is what carries the decision — the clinical-taper analogy is supporting colour and is explicitly demoted to "reasonable analogy" here.

Option A follows from taking one principle seriously rather than patching around it: **the modal user action must not be a state change.** Iterations 1 and 2 tried to satisfy this with a boundary condition — first inclusive (which froze the curve), then strict (which worked, but only because the arithmetic happened to be right). Option A satisfies it structurally: no reflection submission writes the anchor, so there is no boundary to get right, no rounding to accumulate, and no fixed point to reach. The property holds by construction rather than by verification.

The user's stated priorities — predictability, comprehension, trajectory stability, minimal hidden state, lower MVP risk — all point the same way, and the fourth is decisive. Option C's headline benefit *is* a hidden state change. Every defect found across three review passes traced to that one property.

The curve prefill is retained but demoted: under Option A it cannot affect plan state, so it is a UX default (don't nudge the user toward ratifying a bad day) rather than a correctness requirement. This also resolves S10 — iteration 2 could not test the prefill rule because a view-model choice was invisible to a domain test; now the property is *true by construction* and test 15 asserts the independence directly.

#### Consequences

**Positive**
- The taper actually declines under normal use — the property iteration 1 lacked and no criterion tested.
- The curve remains a pure, exhaustively testable function of its parameters.
- The behavioural re-anchor offer protects the struggling user without requiring them to open reflection, closing the gap that Risk 4 previously papered over.
- CloudKit remains genuinely reachable via schema-level discipline (optional relationships, no unique constraints) adopted at zero cost.

**Negative / accepted costs**
- **A user durably ahead of plan does not compound automatically.** They keep the original pace until they explicitly re-anchor via "Adjust baseline". This is the price of removing hidden state changes, and it is the one place Option A is worse product than Option C.
- Reflection overrides are ephemeral, so a user who adjusts every day sees the curve reassert itself daily. If that reads as the app "ignoring" them, the symmetric offer (follow-up 3) is the remedy.
- One code path in the reflection handler rather than three — a simplification, but it means the reflection screen carries less of the taper's meaning and "Adjust baseline" carries more. Settings must therefore be discoverable.
- Asymptotic curve requires an explicit floor and termination story (the Final Step card).
- DTO mapping boilerplate for 7 entities.
- Baseline history is not retained (folded into `UserProfileModel`).
- The plan now depends on trajectory tests being maintained; a future contributor who adds only single-step tests can reintroduce this class of defect.

#### Follow-ups

1. **Confirm the remaining judgement calls with the user** — the Gentle/Steady/Faster rate presets and `floorTarget = 1` are now the most consequential unconfirmed items (see `open-questions.md`). The asymmetric anchor is resolved.
2. **[FIX, iteration 3 — now a pass/fail gate, replacing "if it bites"]** **Step-8 taper rehearsal.** Run the seeded 14-day dataset plus a scripted 60-day simulation. The gate **fails** — and the symmetric offer (follow-up 3) is pulled into scope before ship — if **any** of the following is observed:
   - a reflection submission changes `anchorValue` or `anchorDate` (any direction, any value);
   - the confirm-every-day trajectory diverges from `curveTarget` at any checkpoint;
   - a re-anchor offer changes plan state before the user taps the affirmative action;
   - a re-anchor changes any rendered target for a day ≤ today;
   - a simulated user who is under target on ≥5 of 7 days for three consecutive weeks has no discoverable way to lock in that progress within two taps from Today.
   The gate **passes** only if all five are clean. "Rehearse and see" is not an acceptable outcome; the last bullet is the one that decides whether follow-up 3 ships.
3. **Symmetric thriving-side offer** — "you've been under target 5 of 7 days — want a faster pace?" Deferred from MVP; promoted automatically if the step-8 gate fails on its last bullet.
4. **Baseline history table** if "Adjust baseline" turns out to need an audit trail.
5. **Revisit the iOS floor** — raising to 18.0 buys better SwiftData predicate/migration behaviour if the demo device allows.
6. **Post-MVP CloudKit**: the schema discipline is in place; the remaining work is a `CloudKitStore` conformance plus conflict policy, neither designed here.

---

## I. Judgement Calls Requiring User Confirmation

None of these were confirmed in the interview. Tracked in `/Users/oliver_stevenson/Documents/puffley/.omc/plans/open-questions.md`.

1. Default weekly reduction rate **10%**, Gentle/Steady/Faster = 5/10/15.
2. **`floorTarget = 1`** and the refusal to ever auto-set 0.
3. **Day 0 target = baseline** (no reduction on the first day).
4. ~~The **asymmetric anchor** rule~~ — **RESOLVED, iteration 3.** User directed Option A: immutable anchor, day-only overrides, two consent-gated anchor writers. No longer an open question.
5. The **behavioural re-anchor trigger** (actual > target on ≥5 of trailing 7 calendar days) — replaces iteration 1's ≥3-upward-overrides threshold. Still unconfirmed.
6. ~~The **large-drop confirmation threshold**~~ — **RETIRED, iteration 3.** Feature deleted with Option C; nothing to confirm.
7. **Curve prefill** in reflection rather than actual count — now a UX preference, not a correctness matter. Low stakes.
8. **No multi-day observation period** in onboarding.
9. **iOS 17.0** rather than 18.0.
10. Delay presets **{2, 5, 10, 15}**.
11. **Cravings deferred to step 6**, sessions UI to step 8.
12. **`DayRecord` derived rather than stored**, and **`Baseline` folded into `UserProfileModel`** — both depart from the spec's stated ontology.

---

## J. Changelog — Review Response (iteration 1 → 2)

### Applied

| # | Change | Where |
|---|---|---|
| 1 | **Strict boundary `T < c`.** Confirming the curve is now a no-op on plan state, recorded as `.reflectionConfirm`. `anchorValue` stored in the continuous domain and never assigned a rendered integer. | R-1c, D/Reflection, ADR |
| 2 | **Reflection prefill = `curveTarget(d+1)`**, never today's actual, as an acceptance criterion. Large-drop confirmation added for moves `> r × current`, neutrally framed. | R-1c, D/Reflection, Risk 11 |
| 3 | **Test 11 inverted** (now test 17) — equal-to-curve must *not* move the anchor. New `TaperTrajectoryTests.swift` with the 180-day, 9-combination fidelity assertion and an explicit **decline** assertion, plus an anti-freeze regression test. | G/11–15, G/17 |
| 4 | **`daysSinceAnchor` clamped at `max(0, …)`** with a dedicated onboarding-day test. | R-1, D/Onboarding, G/2 |
| 5 | **`lastWeekTotal == 0` handled** → *"No puffs logged last week"*, never inf/NaN. Test 26 extended. | D/Progress, G/26 |
| 6 | **Steps 4 and 5 swapped** — Reflection now precedes Cravings, matching Risk 3's own cut order. Cravings added to the cut list. | E, Risk 3 |
| 7 | **Risk 4 mitigation corrected.** The override-count trigger cannot fire for a user who stops opening reflection. Replaced with the behavioural trigger (actual > target on ≥5 of trailing 7 days), still consent-gated. | R-1c, Risk 4, G/21 |
| 8 | **Option A re-examined with mitigation, on equal footing.** A is acknowledged as the only option with neither defect and is retained as the documented fallback. C's **symmetric downward ratchet** is now stated explicitly — the criticism that killed B, applied honestly to C. C survives on one named ground (free compounding of success) with three named bounding mitigations. | Options — Reflection, ADR |
| 9 | **Weekly change treated as an estimate** — *"about 18% fewer"* + `EstimateBadge`. `DayRecord → DaySummary` derivation and `Baseline → UserProfileModel` folding both recorded in "Added by this plan" with rationale and cost. | C, D/Progress, Risk 9 |
| 10 | **Risk 6 extended**: all `@Model` relationships optional with defaults, no unique constraints, from day one. **D3 restated** as domain purity / export / testability rather than storage swappability. | D3, Risk 6, D/Cross-cutting, G/40 |
| 11 | **Separate-Domain-target criterion dropped**; the grep retained. `@Model` added to the banned-token list with its own grep. | D/Cross-cutting, G/36, Risk 8 |
| 12 | **Clinical grounding demoted** to "reasonable analogy"; the **structural** scale-invariance argument made explicit and load-bearing for the geometric choice. | Options — Curve, R-1, ADR |
| — | **Principle 6 added**: the modal user action must not be a state change; trajectory tests over single-step tests. | A/Principles |
| — | **Architect's behavioural leash rejected**, per the Critic and independently verified: it destroys the ratchet-down and permits the target to rise. | ADR/Alternatives |

### Not applied, with reasoning

- **The Architect's specific S2 magnitudes** (median 18, 38/42 days over target) are **not cited anywhere**, per instruction — they did not reproduce. The S2 gap is treated as MAJOR, not CRITICAL.
- **The Critic's specific low-noise S2 figure** (cv=0.10 freezing high at 37) is likewise not asserted as fact. My own simulation collapses at both noise levels rather than freezing high at cv=0.10, so the two models disagree on the *sign* of the low-noise failure. I have recorded the disagreement openly in R-1c and the ADR rather than picking a number. The verdict is unaffected: prefill-with-actual is unstable in both models, prefill-with-curve is exact in both, and sign-instability across modelling assumptions is an additional argument against shipping it.
- **Option C not replaced by Option A.** Both reviewers noted A is cleaner. I kept C but reversed the unfair comparison, documented C's downward ratchet as a knowing cost, and installed A as an explicit fallback with a trigger condition (step-8 rehearsal). Downgrading to A now would trade a bounded, tested cost for a prompt on the app's success path.
- **No `--deliberate` escalation.** The defect was mathematical, not risk-surface; SHORT mode with mandatory trajectory tests addresses it. No pre-mortem or expanded e2e/observability plan added — an on-device app with no PII egress, no payments, and no network does not meet the DELIBERATE bar. Say the word and I will produce them.
- **Baseline history still not retained.** Folding `Baseline` into `UserProfileModel` is now disclosed as a spec-ontology departure with the consequence named, and a follow-up recorded, rather than being silently reversed — retaining history costs a table and a migration for a feature nobody asked for.

---

## K. Changelog — Iteration 2-final and Iteration 3

### K-1. Iteration 2-final pass *(previously undocumented)*

These landed after the iteration-2 review but were never recorded in section J. Documented here for traceability. Several are **superseded** by iteration 3.

| # | Change | Status |
|---|---|---|
| F1 | **S8** — `resolveTarget` no longer extrapolates the anchor backwards; materialisation rule (a) persists a `DailyTargetRecord` at first render; `anchorDate` moved to the onboarding day so the `max(0,…)` clamp became a defensive assertion | Live |
| F2 | **S9** — large-drop confirmation gained an absolute clause `AND currentTarget − T > 1` | **Superseded** — feature deleted in iteration 3 |
| F3 | **S10** — `TaperCurve.reflectionPrefill` added as a testable domain entry point, plus a grep criterion over `Features/Reflection` | Live, rationale changed |
| F4 | **C1** — "Adjust baseline" specified as the third anchor writer; R-2/step-8 scope contradiction resolved to Settings, no time gate | Live *(now the second of two writers)* |
| F5 | **C2** — `DaySummary.hasAnyEntries`; unlogged days render as gaps, never under-target, excluded from weekly totals | Live |
| F6 | **C3** — session auto-close respecified as lazy on launch/foreground rather than a timer that cannot fire | Live |
| F7 | **C4** — CSV export shape specified as four flat files; phantom JSON import path removed from criterion | Live |
| F8 | Propagation fixes: test 20 corrected, Risk 4 "first 7 days" withdrawn, test 25a added, `hasAnyEntries` criteria and test 29a added | Partly superseded |

### K-2. Iteration 3 *(this pass)*

**Five remaining document fixes**

| # | Change | Where |
|---|---|---|
| 1 | **Risk 4 corrected** — the behavioural trigger decides only whether to *ask*; consent is mandatory before any plan change; ignored ≠ implied yes. Residual (non-loggers remain invisible) stated plainly rather than papered over. | Risk 4, R-1c, D/Reflection, test 22 |
| 2 | **ADR leash rejection reworded** — rejected for allowing the target to rise **without consent**, since the accepted re-anchor offer also raises the target. The bare monotonicity objection was never discriminating. | ADR/Alternatives |
| 3 | **Step-8 gate made pass/fail** — five explicit fail conditions replace "if it bites". Its Option A/C framing is superseded by the adoption of A, so it now gates the *adopted* design and decides whether follow-up 3 ships. | ADR/Follow-ups |
| 4 | **Background-timer test numbered** — new `DelayTimerTests.swift`, tests 35–38, closing Risk 7's promise of "an explicit background test" that no numbered test provided. | G, Risk 7 |
| 5 | **This changelog section.** | K |

**Asymmetric anchor resolved → Option A**

| Change | Where |
|---|---|
| Option A **selected**; Option C **rejected on the merits** — its headline benefit (automatic compounding) is itself a hidden state change, and all three defects found across three review passes traced to letting a routine action mutate plan state | Options — Reflection, ADR |
| Reflection reduced to **one code path**: no submission writes the anchor, in any direction; overrides apply to `d+1` only | R-1c, D/Reflection |
| Anchor writers reduced from **three to two**, both consent-gated: behavioural offer, Adjust baseline | R-1c, test 25a |
| `.reflectionReanchor` / `.reflectionOverrideUp` collapsed into `.reflectionOverride` | R-1c, D/Reflection |
| **Removed:** large-drop confirmation (feature, criterion, test 20); ratchet-accumulation test 24; Risk 12 | R-1c, D, G, F |
| **Inverted:** test 16 (downward move must *not* move the anchor) | G/16 |
| **Generalised:** test 13 (no-op for every direction), test 19 (one-day override both directions) | G/13, G/19 |
| **Repurposed:** test 15 now asserts prefill *independence* — the trajectory must be identical whether prefill is curve or actual, because neither can touch plan state. Resolves S10 by construction rather than by testing a property the test could not see. | G/15 |
| Curve prefill **demoted** from correctness requirement to UX default | R-1c, ADR, judgement call 7 |
| Judgement call 4 marked **resolved**; call 6 **retired** | I, open-questions.md |
| Risk 13 added: a durably-ahead user is not automatically rewarded — the accepted cost of A | Risk 13 |

**Mascot**

| Change | Where |
|---|---|
| Approved four-state sheet adopted (`design-references/mascot.png`); asset production task with slicing, background removal, glow removal, scale normalisation, export and catalogue steps | §E-M |
| `PuffleyMascot` component + `PuffleyMascotState` enum specified; component is the sole asset call site; accessibility hidden inside the component | §E-M2, file tree |
| Behavioural binding table and prohibition criteria added | §E-M3, §E-M4, D/Mascot |
| Contrast risk flagged: near-white mascot on warm off-white canvas | §E-M5 |

**Scope**

| Change | Where |
|---|---|
| Phases 1–3 defined with deliverables, files, visual checkpoint, tests and commit checkpoint | §E-bis |
| Reconciliation flagged: requested phases are UI-ordered, iteration 2's steps were engineering-ordered. Pure-domain taper math placed in Phase 1 and the store in Phase 2, since Phases 2–3 depend on both. **This is an addition to the phase contents as specified.** | §E-bis |
| Scope conclusion retained unchanged: Phases 1–3 achievable solo in ~one week; all eight steps not | §E-bis |

### K-4. Amendment A1 — behavioural-offer suppression reworded *(Phase 4 build)*

The criterion previously read "declining … suppresses the offer for 7 days." As shipped, `ReflectionState` holds an in-memory `suppressedUntil`, and the app builds a fresh `ReflectionState` each time Reflection is opened — so decline dismisses the offer only for the current reflection presentation, not durably for 7 days across sessions.

**Resolution (user-directed): reword the criterion, don't build durable suppression.** The binding, load-bearing property is unchanged and fully met: declining **and** ignoring the offer never change plan state, and only an explicit "Reset pace" moves the anchor (consent gate). Durable cross-session 7-day suppression would need a persisted field and is deferred, not shipped. Re-surfacing a declined offer on a later reflection is mild re-prompting, never a plan change. Criteria at R-1c, section-D reflection, and test 22 updated to match.

### K-3. Not applied

- **Symmetric "you're ahead" offer** — deferred, not rejected. It closes Option A's one real gap but is a second consent-gated flow against a ≤1-week envelope. Promoted automatically if the step-8 gate fails its last condition.
- **Estimate-helper input bounds** — `docs/ui-spec.md` §8.2 specifies them; this plan still does not. The UI spec is ahead of the plan here. Low risk, but it is an inconsistency and it is listed as an open decision rather than silently fixed.

---

## Confirmation

**Does this plan capture your intent?**
- **"proceed"** — begin implementation via `/oh-my-claudecode:start-work puffley-mvp-consensus-plan`
- **"adjust [X]"** — return to interview to modify
- **"restart"** — discard and start fresh

Note items in section I especially — 12 judgement calls remain unconfirmed, and item 4 (the asymmetric anchor) is the one that produced the iteration-1 defect. It is worth a minute of your attention before implementation starts.
