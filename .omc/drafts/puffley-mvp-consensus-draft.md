# Puffley MVP — Consensus Draft Plan (RALPLAN-DR, SHORT mode)

- Source spec: `/Users/oliver_stevenson/Documents/puffley/.omc/specs/deep-interview-puffley-mvp.md` (ambiguity 11.5%, PASSED)
- Repo state: greenfield, empty, no commits
- Mode: SHORT (no `--deliberate` flag, no high-risk signal — on-device consumer app, no PII egress, no payments)
- Status: DRAFT — for Architect + Critic review

---

## A. RALPLAN-DR Summary

### Principles

1. **The taper loop is the product.** Onboarding → track → craving → reflect → target → repeat. Anything that does not close that loop is cut. Every screen must be reachable within the loop.
2. **Honest data over flattering data.** Estimates are marked, shown as estimates, and never aggregated into a number that implies precision. (Spec constraint: "Data honesty".)
3. **Progress is a trend, never a streak.** A bad day changes one point on a line; it never resets, zeroes, or hides accumulated progress. (Spec R7.)
4. **Non-punitive by construction.** "Gave in" is a data point with neutral typography and neutral colour. There is no red, no broken-chain iconography, no loss language anywhere in the app.
5. **The domain is pure Swift; persistence is an implementation detail.** Taper math, summaries, and export serialisation must be computable and testable with zero SwiftData imports. This is what makes the CloudKit/Supabase swap real rather than aspirational.

### Decision Drivers (top 3)

| # | Driver | Why it dominates |
|---|--------|------------------|
| D1 | **Build envelope: days to ~1 week, solo, demo-quality** | Forces one target, zero third-party deps, materialise-on-demand over precomputed schedules, and a vertical slice by step 3. Kills any option requiring multi-day data collection before the app is useful. |
| D2 | **Taper correctness is load-bearing and demo-visible** | The taper curve is the only real algorithm in the app. If it is wrong or untestable, the Progress screen (the app's thesis) is unfalsifiable. It must be a pure function with unit tests. |
| D3 | **Storage swappability without a backend today** | Spec explicitly requires the abstraction and explicitly forbids the implementation. Drives a DTO-based store protocol, which costs mapping boilerplate — a real, accepted cost. |

### Viable Options — Taper Curve Algorithm

The core question: given baseline `B` puffs/day, produce a declining `DailyTarget(d)`.

#### Option 1 — Linear decrement (fixed puffs off per week)

`target(d) = max(floor, round(B - k · d/7))`, `k` = fixed puffs/week.

| Pros | Cons |
|------|------|
| Trivially explainable: "two fewer per day each week" | Proportional severity escalates brutally. B=60, k=6: week 1 cut is 10% of current; week 9 cut is 43% of current. The taper gets *harder* exactly when withdrawal is worst. |
| Guaranteed termination at a computable date | Requires either a user-chosen end date or an arbitrary `k`; both push a hard deadline into a product that explicitly rejected quit-by-date (spec Non-Goals). |
| Simplest possible unit tests | Late-stage failure is near-certain, and repeated failure is exactly what the non-punitive design is trying to avoid. |

#### Option 2 — Proportional (geometric) decline, daily-smoothed, with floor — **RECOMMENDED**

`rawTarget(d) = B · (1 − r)^(d/7)`, `target(d) = max(floorTarget, roundHalfUp(rawTarget(d)))`, `r` = weekly reduction fraction.

| Pros | Cons |
|------|------|
| Each reduction is a constant *fraction of current use* — the step is always subjectively the same size. This is the structure used in clinical dose-tapering guidance (opioid and benzodiazepine tapers use percentage-of-current-dose steps precisely because fixed absolute decrements become proportionally harsher as dose falls; NRT reduce-to-quit schedules target ~50% of baseline by ~week 6, which is ≈10%/week geometric). **Grounded.** | Asymptotic — never reaches zero, so a floor and a termination story must be specified explicitly (done below). |
| No end date required. Compatible with the spec's rejection of quit-by-date. | "You'll never finish" is a perceptual risk if the UI ever shows a projection to zero. Mitigated by never showing one (R-4 below). |
| Daily smoothing means day-over-day change is tiny (×0.985/day at r=0.10), so no jarring Monday cliff. | Slightly less intuitive to explain than "minus two per week". Mitigated by showing a 4-week preview number, not the formula. |
| Pure function of `(B, r, anchorDate, floor, date)` — exhaustively unit-testable. | |

#### Option 3 — User-chosen end date, curve derived to hit zero

`r` or `k` solved so `target(endDate) = 0`.

| Pros | Cons |
|------|------|
| Maximum user agency; matches how some users think | **Invalidated:** this *is* quit-by-date mode wearing a taper costume. Spec Non-Goals explicitly rejects quit-by-date; R1 chose taper over quit on the merits. Adopting this reverses a settled interview decision. |
| Guaranteed termination | Creates a visible failure deadline — the exact "one difficult day erases progress" dynamic R7 rejected. |

**Selection: Option 2.** Options 1 and 3 are invalidated on spec-conformance grounds (3) and on escalating-difficulty grounds (1), not merely on preference.

### Viable Options — Reflection ↔ Curve Interaction

#### Option A — Day-only override (curve untouched)
Adjustment applies to tomorrow only; day after returns to the curve.
Pro: curve integrity, trivial. Con: a user who genuinely needs a slower pace must re-override every single day; the app feels deaf.

#### Option B — Full re-anchor on every adjustment
Any adjustment becomes the new baseline and restarts the curve.
Pro: maximally responsive. **Con (fatal): upward ratchet.** One hard day permanently flattens the plan, and there is no path back down without manual intervention. Directly violates "one difficult day should not erase progress" — here it doesn't erase progress, it erases the *plan*, which is worse.

#### Option C — Asymmetric anchor ("ratchet down freely, ratchet up only by consent") — **RECOMMENDED**
- Adjustment **≤ curve value** → becomes a new anchor. Progress is locked in; the user is ahead and the curve continues from where they actually are.
- Adjustment **> curve value** → applies to that one day only. The anchor does **not** move. Tomorrow the curve resumes.
- If upward overrides occur on **≥3 of the trailing 7 days**, the app offers (never imposes) a re-anchor: *"Your plan is moving faster than you are. Reset the pace from where you are now?"* Accepting sets a new anchor at the current 7-day median actual count and keeps `r` unchanged.

Pro: hard days cost nothing permanent; good days compound; sustained mismatch is corrected with explicit consent. Con: three code paths instead of one — mitigated by pushing all three into one pure function with a dedicated test file.

---

## B. Resolutions to the 5 Open Questions

### R-1. Taper curve algorithm (LOAD-BEARING)

**Model.** A `TaperPlan` is `(anchorValue: Double, anchorDate: Date, weeklyReductionRate: Double, floorTarget: Int)`.

```
daysSinceAnchor(d)  = calendarDays(from: anchorDate, to: d)          // whole days, user's calendar, local midnight boundaries
rawTarget(d)        = anchorValue * pow(1 - weeklyReductionRate, Double(daysSinceAnchor(d)) / 7.0)
curveTarget(d)      = max(floorTarget, Int(roundHalfUp(rawTarget(d))))
```

**Defaults.**
- `weeklyReductionRate` chosen at onboarding: Gentle `0.05`, Steady `0.10` (default), Faster `0.15`.
- `floorTarget = 1`.
- `anchorValue` = onboarding baseline `B`; `anchorDate` = first full day after onboarding completes.
- Day 0 target equals `B` exactly (no reduction on the first day — the first day is for calibration).

**Grounded vs judgement:**
- *Grounded:* the choice of **proportional over linear** structure, and the ~10%/week default rate. Clinical taper guidance (opioid/benzodiazepine) prescribes percentage-of-current-dose reductions for exactly this reason, and NRT reduce-to-quit protocols reaching ~50% of baseline around week 6 correspond to ≈10.4%/week geometric. `0.9^6.6 ≈ 0.50`.
- *JUDGEMENT CALL — unconfirmed by user:* the three-preset framing (5/10/15%), `floorTarget = 1`, the "day 0 = baseline, no cut" rule, and the entire asymmetric-anchor scheme in R-1c. These are defensible but are my calls, not the user's.

**Floor and termination semantics.**
- Target never renders below `floorTarget` (1). The app **never auto-sets a target of 0.** Auto-zeroing converts a taper into abstinence enforcement — the exact thing R1 rejected.
- When `rawTarget(d) < 1.0` on **3 consecutive days**, Reflection surfaces a one-time, dismissible **Final Step** card offering three choices: *hold at 1/day*, *set target to 0*, *keep tapering my own way*. Default if dismissed or ignored: hold at 1/day, indefinitely. Choosing 0 sets `floorTarget = 0` and is reversible from settings.
- There is no plan end date and no "days remaining" UI anywhere. The Progress screen projects the target line forward **14 days maximum** and never to zero.

**Reflection interaction (Option C, precise):**
```
onReflectionSubmit(chosenTarget T, forDate d+1):
  c = curveTarget(d+1)
  if T <= c:
      plan.anchorValue = Double(T);  plan.anchorDate = d+1
      persist DailyTargetRecord(date: d+1, value: T, source: .reflectionReanchor)
  else:
      // anchor untouched
      persist DailyTargetRecord(date: d+1, value: T, source: .reflectionOverrideUp)

resolveTarget(for date x):
  persisted DailyTargetRecord for x, if one exists   // overrides win, and are immutable history
  else curveTarget(x)                                 // materialise-on-demand

upwardOverrideCount = count of DailyTargetRecord in [x-6, x] with source == .reflectionOverrideUp
if upwardOverrideCount >= 3 -> offer re-anchor prompt (user-consented only)
```

Past `DailyTargetRecord`s are **never retroactively recomputed** when the anchor moves. History is immutable; the curve only governs the future. This is what makes the Progress chart trustworthy.

### R-2. Onboarding depth

**Resolution: single-screen baseline capture with an optional guided estimator. No multi-day observation period. No questionnaire.**

Three screens:
1. **Privacy** — one statement, one button: *"Your data stays on your device unless you choose to export it."* (spec privacy stance, verbatim).
2. **Baseline** — direct numeric entry ("about how many puffs a day?") with an **Estimate helper** disclosure: *times/day you pick up the vape* × *puffs each time* → product, pre-filled into the field, user-editable.
3. **Pace** — Gentle / Steady / Faster, each showing a live preview: *"In 4 weeks, about N a day."* Steady preselected.

Rationale: a multi-day observation phase delays the taper loop by ≥3 days, which is fatal in a ≤1-week build (D1) and makes the app unusable at first launch — directly contradicting the acceptance criterion *"Completing onboarding lands the user in a usable tracking state with a target set for today."* A questionnaire adds screens without adding accuracy for a number the user must ultimately guess anyway.

Compensation for self-report error (self-reported consumption is characteristically under-stated): the onboarding `Baseline` is stored with `isEstimate = true`, and for the first 7 days the Today screen exposes a low-key **"Adjust baseline"** affordance that re-anchors the plan without penalty framing.

### R-3. Session semantics

**Resolution: puffs are standalone-first. `PuffEntry.session` is optional and usually nil.**

- Logging a puff never requires a session. `+1` / `+5` are always one tap.
- If a `VapeSession` is currently open, a logged puff auto-attaches to it. No prompt, no decision.
- Sessions are an optional overlay for users who want gap-between-sessions data.

Rationale: R4 was explicitly a friction-reduction round. Mandatory session membership would require either a start-session tap before every puff (doubling friction, reversing R4) or synthetic auto-sessions from time gaps (invented data, violating Principle 2).

Consequence that must be handled in UI: the *average gap between sessions* secondary metric has no input when the user never uses sessions. It renders as **"—"** with the line *"Start a session to see this"* whenever fewer than 3 sessions exist in the window. It is never fabricated from puff timestamps.

### R-4. iOS deployment target

**Resolution: iOS 17.0. Swift 5.9+, Xcode 15+ (16 preferred).**

SwiftData requires iOS 17; Swift Charts requires 16 — 17.0 is the binding floor. Nothing in the spec needs an iOS 18-only API. Holding at 17.0 maximises device reach at zero cost. *JUDGEMENT CALL:* if the demo device runs iOS 18+, raising the floor to 18.0 buys meaningfully better SwiftData predicate/migration behaviour; flagging as a cheap late-stage option, not taking it by default.

Single app target, iPhone only, portrait only, no iPad/macOS/watchOS. Zero third-party dependencies.

### R-5. Delay timer duration

**Resolution: user-selectable from presets `{2, 5, 10, 15}` minutes, defaulting to 5 on first use, then defaulting to the last-used value (persisted). Not adaptive.**

Rationale: 5 minutes is the standard "Delay" interval in cessation practice (the 4Ds: Delay, Deep-breathe, Drink water, Do something else), and individual urges typically crest and subside on a scale of minutes — grounded enough to justify the default. Presets cost one picker and respect that intensity varies. **Adaptive is explicitly rejected**: adapting duration to predicted craving strength is craving forecasting, which the spec lists under Non-Goals ("Complex prediction, ML, or craving forecasting").

Timer behaviour: runs in-app with a visible countdown; on foreground return it recomputes from `startedAt` (wall-clock, not tick-accumulated). A local notification fires at completion (notification permission requested lazily, at first timer start, and the timer works fully if denied). The user can end the timer early — doing so goes straight to the outcome prompt, and ending early is **not** recorded as "gave in".

---

## C. Requirements Summary

**Inherited verbatim from spec:** SwiftUI + SwiftData, iOS only, entirely on-device, no accounts/auth/backend/sync/network, user-initiated JSON + CSV export via share sheet, swappable storage layer with neither CloudKit nor Supabase implemented, estimates visually distinguished and never presented as exact, no streak as primary metric, ≤1 week solo build at demo polish.

**Added by this plan:** iOS 17.0 floor; zero third-party dependencies; pure-Swift domain layer with no SwiftData import; DTO-based store protocol; taper curve as a pure function; asymmetric anchor adjustment; standalone-first puff ontology.

**Five components** (all active, none deferred): Onboarding, Puff & Session Tracking, Craving Capture & Delay Intervention, Daily Reflection, Progress. Plus two cross-cutting concerns: Storage abstraction, Export.

---

## D. Acceptance Criteria

All spec criteria are inherited. Criteria below marked **[NEW]** are extensions from this plan's resolutions. All are objectively verifiable unless marked **[SUBJ]**.

### Onboarding
- [ ] User can enter a numeric baseline; values outside `1...500` are rejected with an inline message *(spec + [NEW] bound)*
- [ ] **[NEW]** Estimate helper computes `timesPerDay × puffsPerTime` and writes the product into the baseline field, which remains editable
- [ ] **[NEW]** Pace selector offers exactly Gentle/Steady/Faster mapping to `r = 0.05 / 0.10 / 0.15`, with Steady preselected
- [ ] **[NEW]** Each pace shows a 4-week preview equal to `round(B · (1−r)^4)`
- [ ] App generates an initial declining daily target from the baseline *(spec)*
- [ ] **[NEW]** Day 0's target equals the entered baseline exactly
- [ ] Completing onboarding lands in a usable tracking state with today's target set *(spec)*
- [ ] **[NEW]** Onboarding cannot be re-entered after completion; baseline is revisable via "Adjust baseline" instead
- [ ] **[NEW]** Privacy screen displays the exact string *"Your data stays on your device unless you choose to export it."*

### Puff & Session Tracking
- [ ] `+1` logs one `PuffEntry` in a single tap with `isEstimate = false` *(spec)*
- [ ] `+5` logs a single `PuffEntry` with `count = 5, isEstimate = true` *(spec)*
- [ ] Retroactive entry persists with a user-chosen timestamp and `isEstimate = true` *(spec)*
- [ ] **[NEW]** Retroactive timestamps are constrained to `[startOfToday, now]`; future times are not selectable
- [ ] **[NEW]** Every puff-count display sourced from ≥1 estimated entry renders the `~` prefix and the estimate glyph; a display with zero estimated entries renders neither
- [ ] User can start and end a session; start/end timestamps persist *(spec)*
- [ ] **[NEW]** At most one session is open at a time; starting a second is impossible in the UI
- [ ] **[NEW]** A puff logged while a session is open has `session != nil`; logged with none open, `session == nil`
- [ ] **[NEW]** A session left open across a local midnight auto-closes at 23:59:59 with `autoClosed = true`
- [ ] Today's running count is visible against today's target *(spec)*
- [ ] **[NEW]** Undo is available for the most recent puff entry for 5 seconds after logging

### Craving Capture & Delay Intervention
- [ ] Craving logged in one action from the Today screen *(spec)*
- [ ] Logging offers a delay timer *(spec)*
- [ ] **[NEW]** Duration presets are exactly `{2, 5, 10, 15}` min; first-run default 5; subsequent default = last used, surviving app relaunch
- [ ] On completion the app asks whether the craving passed *(spec)*
- [ ] Both `resisted` and `gaveIn` persist against the craving *(spec)*
- [ ] **[NEW]** Timer elapsed time is computed from `startedAt` wall-clock; backgrounding for the full duration still completes it
- [ ] **[NEW]** Ending a timer early routes to the outcome prompt and does not itself record `gaveIn`
- [ ] **[NEW]** A craving dismissed without an outcome persists with `outcome == nil` and is excluded from "cravings delayed" counts
- [ ] "Gave in" carries no punitive framing *(spec)* — **verifiable form:** the gave-in path uses no red/orange system colour, no ✗/⚠ glyph, and no copy containing "fail", "relapse", "lost", "broke", or "streak" **[SUBJ on tone, objective on the enumerated list]**

### Daily Reflection
- [ ] Reflection shows the day's actual count against the day's target *(spec)*
- [ ] User can confirm or adjust tomorrow's target *(spec)*
- [ ] Completing reflection persists tomorrow's `DailyTargetRecord` *(spec)*
- [ ] Tomorrow's tracking uses the target reflection produced *(spec)*
- [ ] **[NEW]** `T ≤ curveTarget(d+1)` moves the anchor to `(T, d+1)` and records `source = .reflectionReanchor`
- [ ] **[NEW]** `T > curveTarget(d+1)` leaves `anchorValue`/`anchorDate` byte-identical and records `source = .reflectionOverrideUp`
- [ ] **[NEW]** With ≥3 `.reflectionOverrideUp` records in the trailing 7 days, the re-anchor offer appears; declining it changes no plan state
- [ ] **[NEW]** Reflection is available once per calendar day and is skippable; skipping falls through to `curveTarget` for the next day
- [ ] **[NEW]** No historical `DailyTargetRecord` value changes when the anchor moves

### Progress
- [ ] Chart shows 7–14 days of puffs/day *(spec)*
- [ ] Actual line rendered against the declining target line/band *(spec)*
- [ ] Under-target days clearly marked *(spec)*
- [ ] Estimated entries visually distinguished from exact *(spec)* — **verifiable form:** days containing estimated entries render a distinct point/hatch treatment and appear in the chart legend
- [ ] Weekly change summary displayed *(spec)* — **verifiable form:** `round((thisWeekTotal − lastWeekTotal) / lastWeekTotal × 100)`; with <7 days of prior data it reads *"Not enough history yet"*, never 0% and never a fabricated figure
- [ ] Secondary metric: average gap between sessions *(spec)*; **[NEW]** renders `"—"` plus *"Start a session to see this"* when fewer than 3 sessions exist in the window
- [ ] Secondary metric: cravings delayed this week *(spec)* — count of cravings with a completed timer and a non-nil outcome
- [ ] No streak is presented as the primary success metric *(spec)* — **verifiable form:** the string "streak" appears nowhere in the shipped UI; grep of `Features/` returns zero non-comment hits
- [ ] **[NEW]** Target line is projected at most 14 days forward and never reaches 0
- [ ] **[NEW]** With <2 days of data the chart shows an empty state, not a degenerate one-point line

### Cross-cutting
- [ ] All data persists via SwiftData across launches *(spec)* — verified by cold-launch after force-quit
- [ ] App functions fully in Airplane Mode *(spec)* — full loop exercised with radios off
- [ ] JSON and CSV export via share sheet *(spec)*
- [ ] **[NEW]** Exported JSON round-trips: re-importing into `InMemoryStore` in a test reproduces every entity with identical field values
- [ ] **[NEW]** CSV is RFC-4180 quoted, UTF-8, ISO-8601 timestamps, and opens in Numbers/Excel with correct column alignment
- [ ] **[NEW]** CSV carries an explicit `is_estimate` column — estimation survives export
- [ ] Storage access is behind an abstraction not leaking SwiftData types into feature code *(spec)* — **verifiable form:** `grep -rn "import SwiftData" Puffley/Features Puffley/Domain Puffley/Export` returns **zero** matches; only `Puffley/Models` and `Puffley/Storage/SwiftData*` may import it
- [ ] **[NEW]** `Domain/` compiles as a target with no SwiftData or SwiftUI dependency
- [ ] **[NEW]** `swift test` (or `xcodebuild test`) passes with zero failures; TaperCurve line coverage ≥90%
- [ ] **[NEW]** Zero third-party package dependencies in the resolved manifest
- [ ] **[NEW]** App builds and runs on an iOS 17.0 simulator

---

## E. Implementation Steps

Proposed structure (paths absolute from repo root `/Users/oliver_stevenson/Documents/puffley`):

```
Puffley.xcodeproj
Puffley/
  PuffleyApp.swift
  Domain/                          # PURE SWIFT — no SwiftData, no SwiftUI
    TaperPlan.swift                # value type: anchorValue, anchorDate, weeklyReductionRate, floorTarget
    TaperCurve.swift               # curveTarget(on:plan:), applyReflection(...), reAnchorSuggestion(...)
    TaperPace.swift                # gentle/steady/faster -> rate, 4-week preview
    PuffRecord.swift               # DTO: id, timestamp, count, isEstimate, sessionID?
    SessionRecord.swift            # DTO: id, startedAt, endedAt?, autoClosed
    CravingRecord.swift            # DTO: id, timestamp, intensity?, delay, outcome?
    CravingOutcome.swift           # enum resisted / gaveIn
    DelayDuration.swift            # enum 2/5/10/15
    DailyTargetRecordDTO.swift     # date, value, source enum
    ReflectionRecordDTO.swift
    DaySummary.swift               # actual, target, underTarget, containsEstimates
    WeeklySummary.swift            # percentChange, avgSessionGap, cravingsDelayed
    SummaryCalculator.swift        # pure aggregation over DTOs
  Storage/
    PuffleyStore.swift             # protocol — DTOs only in/out
    SwiftDataStore.swift           # the only conforming type shipped
    InMemoryStore.swift            # tests + SwiftUI previews
    ModelMapping.swift             # @Model <-> DTO, both directions
  Models/                          # @Model classes; imported ONLY by Storage/
    UserProfileModel.swift
    TaperPlanModel.swift
    DailyTargetModel.swift
    PuffEntryModel.swift
    VapeSessionModel.swift
    CravingModel.swift
    ReflectionModel.swift
  Features/
    Onboarding/{OnboardingFlowView,PrivacyStepView,BaselineStepView,PaceStepView,OnboardingViewModel}.swift
    Tracking/{TodayView,PuffButtonsView,RetroactiveEntrySheet,SessionControlView,TodayViewModel}.swift
    Cravings/{CravingLogButton,DelayTimerView,DelayTimerEngine,OutcomePromptView,CravingViewModel}.swift
    Reflection/{ReflectionView,TargetAdjustView,ReAnchorPromptView,ReflectionViewModel}.swift
    Progress/{ProgressView,TrendChartView,WeeklyChangeCard,SecondaryMetricsView,ProgressViewModel}.swift
    Settings/{SettingsView,AdjustBaselineView,ExportSection}.swift
  Export/
    ExportBundle.swift             # Codable, mirrors DTOs
    JSONExporter.swift
    CSVExporter.swift
    ShareSheet.swift               # UIActivityViewController wrapper
  DesignSystem/
    Theme.swift                    # colours — no punitive red in any outcome path
    EstimateBadge.swift            # the single ~ / glyph treatment, used everywhere
PuffleyTests/
  TaperCurveTests.swift
  ReflectionAdjustmentTests.swift
  SummaryCalculatorTests.swift
  ExportRoundTripTests.swift
  StoreContractTests.swift         # runs against InMemoryStore AND SwiftDataStore
```

### Step 1 — Project skeleton + pure domain + taper math (no UI)
Create the Xcode project (iOS 17.0, iPhone, portrait). Build everything under `Domain/` and `PuffleyTests/TaperCurveTests.swift` + `ReflectionAdjustmentTests.swift`.
**Acceptance:** project builds; `TaperCurve` and reflection-adjustment tests pass; `Domain/` contains zero `import SwiftData` and zero `import SwiftUI`.

### Step 2 — SwiftData models + store abstraction
Write `Models/`, `PuffleyStore`, `SwiftDataStore`, `InMemoryStore`, `ModelMapping`, and `StoreContractTests` (one test suite, executed against both conformances).
**Acceptance:** contract tests green on both stores; `import SwiftData` confined to `Models/` and `Storage/SwiftDataStore.swift` + `ModelMapping.swift`.

### Step 3 — VERTICAL SLICE: Onboarding → Today *(first demoable build)*
Onboarding three screens; `TodayView` with `+1`/`+5`, running count vs today's target, estimate badge. Retroactive sheet. Persistence across relaunch.
**Acceptance:** fresh install → onboard → log puffs → force-quit → relaunch → data and target intact. **This is the demo floor: if the week runs out here, there is still a real product.**

### Step 4 — Cravings + delay timer
Craving log button, duration picker, wall-clock timer engine, local notification, outcome prompt, neutral gave-in path.
**Acceptance:** all Craving criteria pass, including the background-for-full-duration case.

### Step 5 — Daily Reflection + anchor logic wiring
Reflection screen; wire `TaperCurve.applyReflection` through the store; re-anchor prompt.
**Acceptance:** all Reflection criteria pass; the loop is closed — tomorrow's Today screen shows the target Reflection produced.

### Step 6 — Progress + Swift Charts
Trend chart, target band, under-target markers, estimate distinction, weekly change card, two secondary metrics, empty states.
**Acceptance:** all Progress criteria pass; `grep -ri streak Puffley/Features` returns zero non-comment hits.

### Step 7 — Export
`ExportBundle`, JSON + CSV exporters, share sheet in Settings, round-trip test.
**Acceptance:** all Export criteria pass; both files open correctly on-device.

### Step 8 — Polish + sessions completeness + full-loop rehearsal
Session start/end UI and midnight auto-close, undo, transitions, Airplane Mode pass, seeded 14-day demo dataset for the demo path.
**Acceptance:** every criterion in section D checked; full loop rehearsed end-to-end offline.

*Sequencing note:* sessions are deliberately deferred to step 8 because R-3 makes them optional. If time runs out, the app is still complete against its thesis; only the session-gap secondary metric degrades to its documented empty state.

---

## F. Risks and Mitigations

| # | Risk | Mitigation (concrete) |
|---|------|----------------------|
| 1 | **Taper math wrong or untestable**, making Progress unfalsifiable | Curve is a pure function in `Domain/`, no I/O, no `Date()` calls inside (dates are parameters). Step 1 builds it *before* any UI. ≥90% line coverage required. Explicit fixture table of `(B, r, d) → expected` in tests. |
| 2 | **DTO mapping boilerplate eats the week** — the accepted cost of the storage abstraction | Only 7 entities, all flat. Mapping is written once in step 2 and frozen. If it slips past ~half a day, fall back to a narrower protocol exposing DTOs only for the four read paths that feature code actually needs, keeping writes as store methods. Abstraction is preserved either way. |
| 3 | **Scope creep past the one-week envelope** | Step 3 is a hard demo floor; steps 4–7 are individually shippable. Cut order if time runs out: sessions UI → secondary metrics → CSV (keep JSON) → retroactive entry. Never cut: taper curve, reflection loop, estimate distinction. |
| 4 | **Self-reported baseline is badly low**, so day 1 targets are already unreachable and the app reads as punishing | `isEstimate = true` on the baseline; "Adjust baseline" affordance live for the first 7 days; day 0 target equals baseline exactly (no cut on day one); the ≥3-upward-overrides re-anchor prompt catches sustained mismatch automatically. |
| 5 | **Asymptotic curve reads as "I'll never finish"** | No end date, no countdown, no days-remaining anywhere. Target line projects ≤14 days. Final Step card appears only when raw target drops below 1 for 3 consecutive days, and offers a genuine 0 option. |
| 6 | **SwiftData schema churn mid-build** breaks the store on an existing install | Single schema version for the MVP; no migration path shipped. During development, schema change ⇒ delete-and-reinstall (documented in README). Freeze `Models/` at the end of step 2 — DTOs absorb any later shape changes. |
| 7 | **Timer inaccurate across backgrounding** | Elapsed time is always `now − startedAt` wall-clock, never accumulated ticks. Local notification scheduled at start, cancelled on early end. Explicit test for the background case. |
| 8 | **Non-punitive framing degrades under time pressure** in late-stage UI work | Encoded as greppable rules, not taste: banned-word list (`fail`, `relapse`, `lost`, `broke`, `streak`), no red/orange in any outcome path, checked in step 8 as a grep, not a vibe. |
| 9 | **Estimate distinction lost in aggregation** — a `~` that disappears once numbers are summed | `DaySummary.containsEstimates` is computed in the domain layer and carried through every display path and the CSV `is_estimate` column. `EstimateBadge` is the single rendering site. Unit-tested at the summary layer, not just visually. |
| 10 | **"Am I vaping less?" is unanswerable in week 1** because no prior week exists | Explicit `"Not enough history yet"` state rather than a misleading 0% or an extrapolation. Seeded 14-day demo dataset available behind a debug flag for the demo itself. |

---

## G. Verification Steps

### Unit tests — taper curve (`PuffleyTests/TaperCurveTests.swift`)
Covering, at minimum:
1. **Day 0 identity:** `curveTarget(anchorDate) == round(anchorValue)` for `B ∈ {5, 20, 60, 200}` at every rate.
2. **Monotonic non-increase:** for 400 consecutive days, `target(d+1) ≤ target(d)` at each of `r ∈ {0.05, 0.10, 0.15}`.
3. **Half-life fixture:** `B=60, r=0.10, d=46` → raw ≈ 30.0 (±0.5); asserts the proportional structure, not just the code.
4. **Known-value table:** `(B=60, r=0.10)` at d = 0, 7, 28, 84, 182 → 60, 54, 39, 17, 4.
5. **Floor clamping:** for `d` large, `target == floorTarget` and never below; never negative; never 0 while `floorTarget == 1`.
6. **Final-step trigger:** the first day `rawTarget < 1.0` is identified exactly, and the card fires only after 3 consecutive such days.
7. **Rounding boundary:** raw = 2.5 → 3 (half-up), raw = 2.4999 → 2.
8. **DST / timezone:** an anchor spanning a DST transition still yields correct whole-day counts (calendar days, not 86400s arithmetic).
9. **Purity:** identical inputs → identical outputs across repeated calls; no `Date()` captured internally.

### Unit tests — reflection adjustment (`ReflectionAdjustmentTests.swift`)
10. Downward adjustment moves the anchor and `source == .reflectionReanchor`.
11. Equal-to-curve adjustment moves the anchor (boundary is inclusive-down).
12. Upward adjustment leaves `anchorValue` and `anchorDate` unchanged and records `.reflectionOverrideUp`.
13. Upward override affects exactly one day: `resolveTarget(d+2) == curveTarget(d+2)`.
14. Three upward overrides in 7 days triggers the suggestion; two does not; three spread over 9 days does not.
15. Declining the re-anchor mutates no plan state.
16. Historical `DailyTargetRecord` values are unchanged after an anchor move (immutability).
17. Ratchet-down accumulation: five consecutive downward adjustments compound and never revert upward.

### Unit tests — summaries and export
18. `SummaryCalculator` weekly percent change over fixture data; `<7` prior days → `.insufficientHistory`.
19. `avgSessionGap` with 0, 1, 2, 3+ sessions → `nil, nil, nil, value`.
20. `cravingsDelayed` excludes cravings with `outcome == nil`.
21. `DaySummary.containsEstimates` true iff ≥1 constituent entry has `isEstimate`.
22. JSON export → decode → deep-equals the source DTO graph.
23. CSV: embedded commas/quotes/newlines correctly escaped; `is_estimate` column present and correct.

### Contract tests — storage (`StoreContractTests.swift`)
24. One suite, parameterised over `InMemoryStore` and `SwiftDataStore`: create/read/update/delete for each entity, relationship integrity, date-range queries.
25. Persistence across container teardown/rebuild for `SwiftDataStore`.

### Static / structural checks (run in step 8)
26. `grep -rn "import SwiftData" Puffley/Features Puffley/Domain Puffley/Export` → zero matches.
27. `grep -rin "streak" Puffley/Features` → zero non-comment matches.
28. Banned-word grep over user-facing strings: `fail|relapse|lost|broke`.
29. Resolved dependency list is empty.

### Manual / device verification (per component)
- **Onboarding:** fresh install → three screens → Today shows a target == entered baseline.
- **Tracking:** `+1`, `+5`, retroactive; force-quit; relaunch; counts and badges intact.
- **Cravings:** start 5-min timer, background the app for 6 minutes, return → timer complete, outcome prompt shown; choose "gave in" → inspect for red/✗/loss language.
- **Reflection:** adjust down → next day's target follows the new anchor; adjust up → day after returns to the curve.
- **Progress:** with a seeded 14-day dataset, chart renders actual vs target, under-target days marked, estimate legend present, weekly change correct against a hand-computed figure.
- **Export:** share JSON and CSV to Files; open CSV in Numbers; confirm columns and `is_estimate`.
- **Offline:** Airplane Mode on, full loop exercised end-to-end.

---

## Judgement Calls Requiring User Confirmation

Flagged explicitly — none of these were confirmed in the interview:

1. Default weekly reduction rate of **10%**, and the Gentle/Steady/Faster 5/10/15 preset framing.
2. **`floorTarget = 1`** and the refusal to ever auto-set 0.
3. **Day 0 target = baseline** (no reduction on the first day).
4. The **asymmetric anchor** rule (down re-anchors, up is one-day-only) — this is the single most consequential design decision in the plan.
5. The **≥3-upward-overrides-in-7-days** re-anchor trigger threshold.
6. **No multi-day observation period** in onboarding.
7. **iOS 17.0** rather than 18.0.
8. Delay presets **{2, 5, 10, 15}**.
9. Deferring **sessions UI to step 8**.
