# Deep Interview Spec: Puffley — Hackathon iOS MVP

## Metadata
- Interview ID: puffley-mvp-2026-07-20
- Rounds: 7 (+ Round 0 topology gate)
- Final Ambiguity Score: 11.5%
- Type: greenfield (empty git repo, no commits, no source files)
- Generated: 2026-07-20
- Threshold: 0.2
- Threshold Source: default
- Initial Context Summarized: no
- Status: PASSED

## Clarity Breakdown

| Dimension | Score | Weight | Weighted |
|-----------|-------|--------|----------|
| Goal Clarity | 0.90 | 0.40 | 0.360 |
| Constraint Clarity | 0.87 | 0.30 | 0.261 |
| Success Criteria | 0.88 | 0.30 | 0.264 |
| **Total Clarity** | | | **0.885** |
| **Ambiguity** | | | **0.115** |

## Topology

| Component | Status | Description | Coverage |
|-----------|--------|-------------|----------|
| Onboarding | active | First-run: capture consumption baseline, establish taper mode and initial daily target | Purpose fixed in R1; acceptance criteria are the weakest of the five — see Open Questions |
| Puff & Session Tracking | active | Log puff entries (atomic unit) and start/end vaping sessions | Unit and friction model fixed in R4 |
| Craving Capture & Delay Intervention | active | Log a craving, run a delay timer, confirm outcome | Outcome model fixed in R3 |
| Daily Reflection | active | Review the day's stats, then set tomorrow's target | Content and output fixed in R5 |
| Progress | active | Trend chart answering "am I gradually vaping less?" | Fully specified in R7 |

No components were deferred.

## Goal

Puffley is an iOS app that helps a user **gradually reduce** vaping through a taper loop, not abstinence enforcement.

The user establishes a baseline at onboarding and receives a declining daily puff target. Throughout the day they log puffs (low-friction, imprecision permitted) and sessions. When a craving hits, they log it and run a delay timer, then confirm whether the craving passed or they gave in — both outcomes are recorded without penalty framing. At day's end, a reflection shows the day's numbers against target and the user confirms or adjusts tomorrow's target, closing the taper loop. Progress visualises the trajectory over 7–14 days.

The single question the app exists to answer: **"Am I gradually vaping less?"**

## Constraints

- **Platform:** iOS, SwiftUI
- **Persistence:** SwiftData, entirely on-device
- **No** accounts, authentication, backend, sync, or network dependency in the MVP
- **Export:** user-initiated only — JSON (full structured data), CSV (puff/session history), via share sheet
- **Privacy stance:** "Your quitting data stays on your device unless you choose to export it"
- **Modularity:** storage layer kept swappable so CloudKit or Supabase can be added later — but neither is implemented now
- **Data honesty:** estimated puff entries must be visually distinguishable from exact logs and must never be presented as precise
- **No streak-based gamification as a primary metric** — one difficult day must not erase visible progress
- **Build envelope:** days to roughly a week, solo, targeting demo-quality polish

## Non-Goals

- Payments, subscriptions, or monetisation
- Social feed, sharing, or any multi-user surface
- Complex prediction, ML, or craving forecasting
- User accounts, authentication, cloud sync
- CloudKit / Supabase integration (design for it; do not build it)
- Streaks as the headline success metric
- Quit-by-date mode (taper only — explicitly chosen over quit mode in R1)

## Acceptance Criteria

### Onboarding
- [ ] User can enter a current consumption baseline
- [ ] App generates an initial declining daily target from that baseline
- [ ] Completing onboarding lands the user in a usable tracking state with a target set for today

### Puff & Session Tracking
- [ ] User can log a puff with a single tap (+1) and a batch tap (+5)
- [ ] User can enter puffs retroactively for earlier in the day
- [ ] Batch and retroactive entries are persisted with an `isEstimate` flag set
- [ ] User can start and end a vaping session; the session records start/end timestamps
- [ ] Today's running count is visible against today's target

### Craving Capture & Delay Intervention
- [ ] User can log a craving in one action
- [ ] Logging a craving offers a delay timer
- [ ] On timer completion the app asks whether the craving passed
- [ ] Both "resisted" and "gave in" outcomes are persisted against the craving
- [ ] Choosing "gave in" carries no punitive UI framing

### Daily Reflection
- [ ] Reflection presents the day's actual count against the day's target
- [ ] User can confirm or adjust tomorrow's target from within reflection
- [ ] Completing reflection persists tomorrow's `DailyTarget`
- [ ] The taper loop is closed: tomorrow's tracking uses the target reflection produced

### Progress
- [ ] Chart shows 7–14 days of puffs/day
- [ ] Actual-use line rendered against a declining target line or band
- [ ] Under-target days are clearly marked
- [ ] Estimated entries are visually distinguished from exact logs
- [ ] Weekly change summary displayed (e.g. "18% fewer puffs than last week")
- [ ] Secondary metric: average gap between sessions
- [ ] Secondary metric: cravings delayed this week
- [ ] No streak is presented as the primary success metric

### Cross-cutting
- [ ] All data persists locally via SwiftData across app launches
- [ ] App functions fully with no network connection
- [ ] User can export JSON and CSV via the share sheet
- [ ] Storage access is behind an abstraction that does not leak SwiftData types into feature code

## Assumptions Exposed & Resolved

| Assumption | Challenge | Resolution |
|------------|-----------|------------|
| Goal is "quit vaping" | R1 — quit by date, taper, or awareness only? | **Taper.** Declining target; a win is staying under today's target |
| Scope is a normal hackathon sprint | R2 — what is the actual envelope? | Days to a week, demo-quality polish; backend became plausible but was later rejected on merit |
| Delay timer is self-evidently useful | R3 — what counts as a *successful* delay? | Explicit user confirmation of resisted vs. gave in; both recorded. Gives Progress a real metric |
| Users will manually log every puff (CONTRARIAN) | R4 — is per-puff logging realistic, or is the unit wrong? | Unit retained, but friction reduced (+1/+5, retroactive) and imprecision made explicit via `isEstimate`. Honesty about estimation became a binding constraint |
| Reflection is a nice-to-have | R5 — what does completing one produce? | Made load-bearing: reflection emits tomorrow's target, closing the taper loop |
| A backend is worth having (SIMPLIFIER) | R6 — what is the simplest infra that still delivers the loop? | Local-only. No accounts/auth/backend/sync. Export instead of sync. Modular storage for later |
| Streaks motivate taper users | R7 — what makes Progress "right"? | Rejected. Trend over streaks: "one difficult day should not erase progress" |

## Technical Context

Greenfield — the repository is empty (no commits, no source files, no package manifest). No existing conventions constrain the build.

Implied stack: SwiftUI + SwiftData, iOS-only, single target, no third-party dependencies required by anything in this spec. Charting can use Swift Charts (first-party), keeping the dependency count at zero.

## Ontology (Key Entities)

| Entity | Type | Fields | Relationships |
|--------|------|--------|---------------|
| User | core domain | baseline, taperMode, createdAt | has many DayRecords |
| Baseline | supporting | puffsPerDay, capturedAt | belongs to User |
| DailyTarget | core domain | date, targetPuffs, source (onboarding/reflection) | belongs to DayRecord |
| PuffEntry | core domain | timestamp, count, isEstimate | belongs to DayRecord, optionally to Session |
| Session | core domain | startedAt, endedAt | has many PuffEntries |
| Craving | core domain | timestamp, intensity? | has one DelayTimer, has one CravingOutcome |
| DelayTimer | supporting | duration, startedAt, completedAt | belongs to Craving |
| CravingOutcome | core domain | resolution (resisted/gaveIn), confirmedAt | belongs to Craving |
| Reflection | core domain | date, reviewedStats, nextTarget | produces DailyTarget |
| DayRecord | core domain | date, actualCount, target, underTarget | aggregates PuffEntries, Sessions, Cravings |
| WeeklySummary | derived | percentChange, avgSessionGap, cravingsDelayed | derived from DayRecords |
| ExportBundle | supporting | format (json/csv), generatedAt | serialises all entities |

## Ontology Convergence

| Round | Entity Count | New | Changed | Stable | Stability Ratio |
|-------|-------------|-----|---------|--------|----------------|
| 1 | 9 | 9 | - | - | N/A |
| 2 | 9 | 0 | 0 | 9 | 100% |
| 3 | 10 | 1 (CravingOutcome) | 0 | 9 | 90% |
| 4 | 10 | 0 | 1 (Puff → PuffEntry) | 9 | 100% |
| 5 | 10 | 0 | 0 | 10 | 100% |
| 6 | 11 | 1 (ExportBundle) | 0 | 10 | 91% |
| 7 | 12 | 1 (WeeklySummary) | 0 | 11 | 92% |

The model converged early and stayed stable. New entities in rounds 6–7 were additive infrastructure and derived views, not churn in the core domain.

## Open Questions (residual — not blocking, but unresolved)

These sit inside the 11.5% residual ambiguity and should be settled before or during planning:

1. **Taper curve algorithm.** How is the declining target computed from the baseline? Fixed percentage per week? Fixed decrement? User-chosen end date? Reflection lets the user adjust it, but the *initial* curve is unspecified — this is the largest remaining gap.
2. **Onboarding depth.** Never directly interrogated. How is the baseline captured — single number, a few days of tracking first, or estimated from a short questionnaire?
3. **Session semantics.** Must a puff belong to a session, or can puffs be logged standalone? The ontology currently allows both; confirm intent.
4. **iOS deployment target.** Unstated. SwiftData requires iOS 17+, which is likely fine but should be explicit.
5. **Delay timer duration.** Fixed (e.g. 5 min), user-configurable, or adaptive?

## Interview Transcript

<details>
<summary>Full Q&A (Round 0 + 7 rounds)</summary>

### Round 0 — Topology confirmation
**Q:** Seven listed items grouped into 5 top-level components — correct?
**A:** Looks right — 5 components (Onboarding; Puff & Session Tracking; Craving Capture & Delay Intervention; Daily Reflection; Progress)

### Round 1 — Onboarding / Goal Clarity
**Q:** What is the user trying to do, and what does the app treat as a win?
**A:** Taper — reduce over time. Baseline plus declining target; a win is staying under today's target.
**Ambiguity:** 68% (Goal 0.55, Constraints 0.15, Criteria 0.20)

### Round 2 — cross-cutting / Constraint Clarity
**Q:** What's the build envelope — time and team?
**A:** Longer — days to a week; demo-quality polish; backend plausible.
**Ambiguity:** 59% (Goal 0.57, Constraints 0.40, Criteria 0.22)

### Round 3 — Craving & Delay / Success Criteria
**Q:** What outcomes exist after a delay timer, and which counts as success?
**A:** Resisted vs gave in, user confirms. Both recorded.
**Ambiguity:** 46% (Goal 0.68, Constraints 0.42, Criteria 0.48)

### Round 4 — Puff & Session Tracking / Constraint Clarity — CONTRARIAN
**Q:** Is manual per-puff logging realistic, or is the tracking unit wrong?
**A:** Keep per-puff, but batch entry (+1/+5), retroactive, with an explicit estimate flag.
**Ambiguity:** 39% (Goal 0.75, Constraints 0.55, Criteria 0.50)

### Round 5 — Daily Reflection / Success Criteria
**Q:** What does the daily reflection consist of, and what does completing one produce?
**A:** Stats review plus set tomorrow's target — reflection produces the next DailyTarget.
**Ambiguity:** 31% (Goal 0.83, Constraints 0.55, Criteria 0.65)

### Round 6 — cross-cutting / Constraint Clarity — SIMPLIFIER
**Q:** What's the simplest infrastructure that still delivers the full taper loop?
**A:** SwiftData on-device. No accounts, auth, backend, sync, or network. User-initiated export: JSON (full structured), CSV (puff/session history), share sheet. Positioned as "your quitting data stays on your device unless you choose to export it." Storage layer modular so CloudKit or Supabase can be added later, but neither implemented now.
**Ambiguity:** 20.1% (Goal 0.85, Constraints 0.85, Criteria 0.68)

### Round 7 — Progress / Success Criteria
**Q:** What's on the finished Progress screen?
**A:** 7–14 day trend chart, estimated puffs/day against personalised taper target. Actual-use line; declining target line or band; under-target days clearly marked; estimated entries visually distinguished from exact logs; weekly change summary ("18% fewer puffs than last week"). Two secondary metrics below: average gap between sessions, cravings delayed this week. No streaks as the main success metric — one difficult day should not erase progress. Screen stays focused on one question: "Am I gradually vaping less?"
**Ambiguity:** 11.5% (Goal 0.90, Constraints 0.87, Criteria 0.88)

</details>

---
**Status: PENDING APPROVAL** — no implementation has begun.
