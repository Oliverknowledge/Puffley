# Phase: Recovery Engine & Consented Preparation — API Contract (frozen)

Fully on-device. No AI/accounts/network/payments/social/gamification/streaks. **Additive** to the
existing app: Today, Progress, taper, tracking, craving, export, widget, Action Button, App Intents,
Controls, and Live Activities are all preserved and unmodified in behaviour.

This phase implements exactly five pieces: **(1) RecoveryEngine**, **(2) evidence & confidence rules**,
**(3) risk-window preparation offer**, **(4) prepared-intervention delivery**, **(5) outcome
measurement**. Nothing else — no poetic Recovery Story, no identity claims, no location, no Core
Motion, no adaptive taper, no AI chat, no new dashboards.

---

## 0. The meaning of "pre-arm" (platform feasibility — DOCUMENTED before implementation)

Inspected surfaces: `LiveActivityController` (ActivityKit), `UserNotificationScheduler`
(`UNUserNotificationCenter`), `StartCravingDelayIntent`/`ReportCravingIntent` (App Intents),
`PuffleyControls` (ControlWidget), the widget extension target, and app-group storage.

**What iOS genuinely permits, on-device, with no server:**

| Capability | Verdict | Mechanism |
|---|---|---|
| Reach the user at a future clock time while the app is closed / device locked | **YES** | `UNCalendarNotificationTrigger` / `UNTimeIntervalNotificationTrigger` — fires regardless of app state, subject to notification permission. |
| One-tap launch into the delay from the Lock Screen / Control Center / Action Button, any time | **YES** | Existing `ControlWidget` (`StartCravingDelayControl`) + App Intents. Not time-bound — the user initiates. |
| Start a Live Activity **now**, from the app (foreground) | **YES** | `Activity.request` — app process only (confirmed in `LiveActivityController`). |
| **Auto-start** a Live Activity at a future risk window, on-device | **NO** | ActivityKit has no on-device future-scheduling. Push-to-start requires APNs; Puffley has no server. **REJECTED.** |
| **Auto-start** the delay timer without a user tap | **NO — by product choice** | Violates "no hidden automation" and consent model. **REJECTED.** |
| Guaranteed background execution at a precise time | **NO** | `BGTaskScheduler` is best-effort and imprecise. **REJECTED** as a trigger; notifications are the reliable path. |

**Therefore "pre-arm" is defined as:**

> With the user's **explicit per-offer consent**, Puffley schedules a **local notification** for the
> next occurrence of the identified risk window. Nothing starts automatically. When the notification
> fires, tapping it opens Puffley **pre-filled** with the user's chosen delay duration, so the delay
> (and its Live Activity) begin with **one deliberate tap in the foreground** — an unambiguously
> permitted action. The user's riskiest window is thus met with a prepared, single-tap intervention,
> not a surprise and not an automation.

**Degradation (never a dead end):**
- Notification permission denied / undetermined → the preparation still records the intent and the
  user is told plainly that a timed reminder can't be shown; the **always-available** manual Control /
  Action Button / in-app "I'm having a craving" delay remains fully usable.
- Live Activities off → the delay runs without one, exactly as today.
- Minimal mode → no insight, no offer; the manual delay + Controls remain the whole surface.

**Explicitly NOT claimed anywhere in UI or code comments:** that a Live Activity or delay begins by
itself at a future time; that Puffley runs in the background to watch for the window; that the
notification action starts the delay without the app coming forward. The notification is a *reminder
that pre-fills a one-tap start*, nothing more.

---

## 1. RecoveryEngine — domain API (Agent A; pure Swift)

`Puffley/Features/Recovery/` — **no** `import SwiftUI`, `SwiftData`, `ActivityKit`, `UserNotifications`,
or `WidgetKit` anywhere under this tree except `Views/`/`State/` (Agent B). The engine is a pure enum
of static functions; it **never** reads `Date()` (all time injected) and **never mutates** its inputs.

### 1.1 Inputs

The engine consumes the existing value types read-only: `[PuffEntry]` (`timestamp`, `count`,
`isEstimate`, `sessionId`), `[Craving]` (`timestamp`, `startedAt`, `endedAt?`, `delayMinutes`,
`outcome?`, and the new `wasPrepared` flag — see §6), plus an injected `Calendar` (carrying timezone)
and `now: Date`.

### 1.2 Risk-event model (the single defensible signal)

A **risk event** is one moment of vulnerability. `E = { each PuffEntry.timestamp } ∪ { each
Craving.startedAt }`. **Each event contributes weight 1**, regardless of `PuffEntry.count` or
`isEstimate`. Rationale (data honesty, Principle 2): we detect *when* vulnerability clusters, not *how
much* — weighting by `count` would let a single `+5` estimate dominate a window dishonestly. This is a
frozen decision; document it in code.

### 1.3 Time buckets

Fixed **2-hour** local-time buckets, 12 per day: `bucket(event) = floor(localHour / bucketHours)`,
`localHour` taken from the injected calendar's timezone. No fake precision (never "4:17 PM"); a window
is rendered as e.g. **"4–6 PM"**. `bucketHours` is configurable (§4) — the default is 2. DST: an event
is bucketed by the **wall-clock hour the user actually experienced** (its local hour under the given
calendar); historical events are never DST-corrected — the experienced hour is the behaviourally
meaningful one. Document.

### 1.4 Output — `RecoveryInsight`

```swift
public struct RecoveryInsight: Equatable, Sendable {
    public let riskWindow: RiskWindow?          // nil ⇒ nothing safe to display (§3)
    public let confidence: InsightConfidence    // .insufficient | .tentative | .established
    public let loggingConsistency: LoggingConsistency  // .stable | .unstable | .unknown
    public let dataState: DataState             // .empty | .sparse | .sufficient
    public let comparison: PreparednessComparison?     // §6; nil until enough paired samples
    public let evidence: InsightEvidence        // for the "How was this calculated?" sheet
}

public struct RiskWindow: Equatable, Sendable {
    public let startHour: Int          // 0...22, multiple of bucketHours
    public let endHour: Int            // startHour + bucketHours, may be 24
    public let eventCount: Int         // events in this bucket
    public let distinctDays: Int       // distinct calendar days contributing
    public let runnerUpCount: Int      // second-highest bucket (for evidence/dominance)
}

public enum InsightConfidence: Equatable, Sendable { case insufficient, tentative, established }
public enum LoggingConsistency: Equatable, Sendable { case unknown, stable, unstable }
public enum DataState: Equatable, Sendable { case empty, sparse, sufficient }

public struct InsightEvidence: Equatable, Sendable {
    public let totalEvents: Int
    public let observationSpanDays: Int         // first event day … now, inclusive
    public let loggedDays: Int                  // distinct days with ≥1 event
    public let bucketCounts: [Int]              // 12 entries, index = bucket, for the sheet
    public let bucketHours: Int
}
```

### 1.5 Primary entry point

```swift
public enum RecoveryEngine {
    public static func insight(puffs: [PuffEntry],
                               cravings: [Craving],
                               now: Date,
                               calendar: Calendar = .current,
                               config: RecoveryConfig = .default) -> RecoveryInsight

    /// §6 — descriptive, never causal. nil when either arm has < config.minComparisonSamples.
    public static func preparedness(cravings: [Craving],
                                    calendar: Calendar,
                                    config: RecoveryConfig) -> PreparednessComparison?
}
```

---

## 2. Evidence & confidence rules (Agent A) — exact formulas

Let `c1` = top bucket count, `c2` = runner-up count, `|E|` = total events, `span` = calendar-day span
from earliest event to `now` inclusive, `topDays` = distinct days contributing to the top bucket.

**Gate 1 — data sufficiency (else `riskWindow = nil`, `confidence = .insufficient`):**
- `|E| ≥ minTotalEvents` (default **15**), **and**
- `span ≥ minSpanDays` (default **14**), **and**
- `topDays ≥ minDistinctDaysTopBucket` (default **3**) — guards against one binge day.

**Gate 2 — dominance (else `riskWindow = nil`, `confidence = .insufficient`):** both must hold —
- `c1 ≥ dominanceRatio · c2` (default ratio **1.5**), **and**
- `c1 − c2 ≥ minDominanceMargin` (default **3**).
A tie (`c1 == c2`) fails ratio and is naturally suppressed. **Deterministic tie-break** for *which*
bucket is "top" when counts are equal: the **earlier** bucket (lower `startHour`).

**Confidence when both gates pass:**
- `.established` iff `c1 ≥ 2·c2` **and** `|E| ≥ 20`.
- `.tentative` otherwise (dominant but modest, or fewer events) — shown with softer, still-factual copy.

**`dataState`:** `.empty` (|E| == 0) → `.sparse` (0 < |E| < minTotalEvents **or** span < minSpanDays)
→ `.sufficient` (both met). Independent of dominance so the UI can distinguish "still learning" from
"learning, but no single window stands out yet."

### 3. When there is no safe claim

`riskWindow == nil` covers: empty, sparse, and sufficient-but-no-dominant-window. The engine **never**
invents a window. The UI shows a calm learning state (§7). The manual delay is always offered.

---

## 3b. Logging-consistency guard (Agent A) — reduced logging ≠ improvement

The engine **must not** interpret a drop in logging as behavioural improvement, and in this phase it
produces **no trend or "trigger graduated" claim at all** (those are cut). The guard instead governs
whether any *encouraging framing* (§4) and the *preparedness comparison* (§6) may appear.

Compute over the observation window split into an **earlier half** and **recent half** by calendar days:
- `density(half) = distinctLoggedDays(half) / calendarDays(half)`.
- `loggingConsistency = .unstable` iff `density(recent) < consistencyFloor` (default **0.35**)
  **or** `density(recent) < consistencyDropRatio · density(earlier)` (default ratio **0.5**).
- `.stable` iff neither trips. `.unknown` iff span too short to split (`span < minSpanDays`).

**Effect of `.unstable`:** suppress all encouraging framing and suppress the preparedness comparison
(return `comparison = nil`). The **risk window may still show** if Gates 1–2 pass — it is an observed
fact about the events that *were* logged and asserts nothing about improvement. No copy, in any mode,
may say use "went down", a window "disappeared", or a trigger was "beaten". Enforced by test
(`NoImprovementClaimTests`, §11) scanning generated copy for a denylist.

---

## 4. Presentation modes (Agent A owns copy; Agent B owns layout)

`PresentationMode` (Agent A): `.factual` (default), `.encouraging`, `.minimal`. Persisted via
`RecoveryPreferences` (§9, orchestrator). Copy is generated by pure functions in
`RecoveryCopy.swift` returning plain `String`s (testable, no SwiftUI):

- **Factual (default):** observation + offer only. E.g. *"Your most-recorded window is 4–6 PM.
  23 records across 14 days."* No interpretation, no causality.
- **Encouraging:** the identical factual evidence with **restrained** supportive framing (e.g. a calm
  lead-in), **only** when `loggingConsistency == .stable`. Never an identity claim
  ("you're becoming…"), never a causal overstatement. If logging is unstable, encouraging copy falls
  back to factual.
- **Minimal:** **no** behavioural interpretation is produced at all — the engine's copy layer returns
  the empty/opt-out variant and the UI shows only the manual preparation control. The intervention
  remains fully usable.

`RecoveryCopy` functions take `(RecoveryInsight, PresentationMode)` and never fabricate a number that
isn't in `InsightEvidence`.

---

## 5. The loop — Observe → Explain → Offer → Act → Measure

- **Observe** (A): `RecoveryEngine.insight(...)` derives a supported `RiskWindow` or `nil`.
- **Explain** (A copy + B UI): show the window, event count, observation period, a quiet confidence
  indicator, and an optional "How was this calculated?" evidence sheet (from `InsightEvidence`).
- **Offer** (B UI → orchestrator scheduler): explicit prompt — *"Prepare a 5-minute delay for this
  window?"* The user may **accept**, **change duration** (reuses `DelayDuration` presets), **decline**,
  **disable future offers**, or **switch to Minimal mode**. Declining changes **no** behavioural or
  taper state.
- **Act** (orchestrator): on accept, schedule the pre-arm notification (§0) for the next occurrence of
  the window and persist a `Preparation`. When it fires and the user taps, the app opens pre-filled and
  the existing delay + Live Activity begin on one tap. **No** business logic is duplicated — this reuses
  `CravingState`/`CravingActionService`, `DelayTimer`, the Control, the widget, and
  `LiveActivityController`.
- **Measure** (A + orchestrator): record offer shown / accepted / declined, prepared-window start,
  whether launched, craving outcome, delay duration, prepared-vs-unprepared (§6).

---

## 6. Measurement & the preparedness comparison

**Additive model change (orchestrator):** `Craving` gains `wasPrepared: Bool = false` (defaulted,
CloudKit-safe; `SwiftDataCravingStore` maps it additively). A craving started via the prepared path
(notification tap → pre-filled delay, or the prepared entry point) is stamped `wasPrepared = true`.

**New persistence (orchestrator):** `Preparation` value type + `PreparationStore`
(`InMemory` + `SwiftDataPreparationStore` via `SharedStore.url(for: "Preparations.store")`):

```swift
public struct Preparation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let windowStartHour: Int
    public let windowEndHour: Int
    public let targetFireDate: Date          // next occurrence of the window
    public let durationMinutes: Int
    public var state: PreparationState        // .scheduled | .notificationUnavailable | .launched | .expired | .cancelled
    public var launchedCravingID: UUID?
}
public enum PreparationState: String, Codable, Sendable {
    case scheduled, notificationUnavailable, launched, expired, cancelled
}
```

**`PreparednessComparison` (Agent A, descriptive only):**

```swift
public struct PreparednessComparison: Equatable, Sendable {
    public let preparedResisted: Int
    public let preparedTotal: Int
    public let unpreparedResisted: Int
    public let unpreparedTotal: Int
}
```

Derived from `Craving` records only: split resolved cravings (`outcome != nil`) by `wasPrepared`; count
`.resisted` vs total per arm. Returns `nil` when **either** arm has `< minComparisonSamples`
(default **5**) or when `loggingConsistency == .unstable`. **No causal claim** — the UI shows the two
rates side by side, labelled as observation ("In prepared windows: 6 of 8 passed. In other windows:
9 of 20."), never "preparing works".

---

## 7. Sparse / inconsistent / bad-week behaviour (frozen copy intent)

- **Sparse** (`dataState == .sparse`): suppress every risk claim; show *"Puffley is still learning your
  rhythm."*; keep the manual delay + Controls; never fabricate an insight.
- **Inconsistent** (`loggingConsistency == .unstable`): suppress trends/improvement language and the
  comparison; state *"Puffley needs a bit more consistent information first."*; never pressure the user
  to log.
- **Bad week** (orchestrator/UI policy): never show failure language. Offer a **smaller, easier**
  preparation — prepare **one** window instead of several. Do **not** silently loosen or tighten the
  taper; every change stays consented. "Bad week" is detected from the existing `ProgressReport`
  trend/weekly-change signals (already computed) — this phase adds no new taper logic.

---

## 8. UI ownership (Agent B) — SwiftUI, additive

New under `Puffley/Features/Recovery/`:
- `Views/RiskWindowCard.swift` — the insight card (window, count, period, quiet confidence indicator,
  "How was this calculated?" affordance). Renders the `.factual/.encouraging/.minimal` variants from
  `RecoveryCopy`. Palette-compliant (never red/orange; `Palette.primary`/`accent`).
- `Views/EvidenceSheet.swift` — evidence from `InsightEvidence` (bucket bars, totals, period).
- `Views/PreparationOfferView.swift` — the explicit offer with accept / change-duration / decline /
  disable-offers / go-Minimal, driven by `RecoveryState`.
- `Views/PreparedStateView.swift` — shows an active preparation (window + time), with a cancel affordance.
- `Views/RecoveryModePicker.swift` — Factual / Encouraging / Minimal selector (standalone view;
  orchestrator mounts it in Settings).
- `State/RecoveryState.swift` — `@MainActor @Observable`; consumes `RecoveryEngine`, a
  `PreparationScheduling` protocol, `PreparationStore`, `RecoveryPreferences`, and read-only puff/craving
  stores. Exposes `static preview(...)` factories for every state (empty/sparse/tentative/established/
  unstable/prepared/comparison), mirroring the codebase's preview convention for `-DEBUG` visual
  validation.

Agent B **must not**: implement engine formulas, duplicate persistence, edit `project.pbxproj`, edit
`PuffleyApp.swift`, or edit intents/extensions. B codes against the **skeleton** (§10) the orchestrator
commits first, so B's worktree compiles before A's bodies land.

---

## 9. Orchestrator ownership (integration)

- This contract; the `wasPrepared` field + `SwiftDataCravingStore` mapping; `Preparation` +
  `PreparationStore` (+ `SwiftDataPreparationStore`, `InMemory`).
- `PreparationScheduling` protocol + `UserNotificationPreparationScheduler`
  (`UNCalendarNotificationTrigger` for the next window occurrence, carrying `preparationID` +
  `durationMinutes` in `userInfo`) + `NoopPreparationScheduler`.
- `RecoveryPreferences` — app-group `UserDefaults`-backed (`PresentationMode` + `offersEnabled`),
  behind a pure protocol Agent A/B consume.
- Notification-tap handling (`UNUserNotificationCenterDelegate`) + deep-link routing in
  `PuffleyApp`/`RootRouter` → a **pre-filled** `CravingState` (duration preset, `wasPrepared = true`).
- App Intent / App Shortcut additions if needed for the prepared entry; mounting `RiskWindowCard` on
  the Progress screen and `RecoveryModePicker` in Settings.
- `DemoDataSeeder` update so the seed yields a **genuine dominant risk window** clearing Gates 1–2
  (≥15 events, span 14 days, one 2-hour bucket dominating by ratio ≥1.5 and margin ≥3), plus some
  `wasPrepared` cravings so the comparison can render — with **every displayed number verified true**.
- `project.pbxproj` / target / entitlement changes **only if** cross-target membership is required
  (notifications are app-target; expected: none for the widget).
- Integration, Debug + Release builds, full test suite, simulator demo-flow verification.

---

## 10. Compiling skeleton (orchestrator commits first)

Before A/B launch, the orchestrator commits a **compiling** skeleton on the feature branch: all §1/§6
public types, the `RecoveryConfig` with default constants, the `PresentationMode`/preferences and
`PreparationScheduling`/`PreparationStore` protocols, and `RecoveryEngine` static funcs returning safe
defaults (`insight → .empty`-style, `preparedness → nil`). This lets Agent B compile its UI and Agent A
replace the stub bodies without either colliding. Baseline: existing suite stays green after the
skeleton.

---

## 11. Ownership map (non-overlapping)

| Path | Owner |
|---|---|
| `Puffley/Features/Recovery/Models/**`, `RecoveryEngine.swift`, `RecoveryCopy.swift`, `RecoveryConfig.swift` | **Agent A** |
| `PuffleyTests/Recovery/**` (engine/threshold/consistency/measurement/copy tests) | **Agent A** |
| `Puffley/Features/Recovery/Views/**`, `State/RecoveryState.swift` | **Agent B** |
| `Craving.swift` (`wasPrepared`), `SwiftDataCravingStore`, `Preparation*`, `PreparationScheduling`, `RecoveryPreferences`, `PuffleyApp`/routing, intents, `DemoDataSeeder`, `ProgressView` mount, `SettingsView` mount, `project.pbxproj`, skeleton | **Orchestrator** |
| Adversarial validation tests (added after integration) | **Agent C** |

Agents A and B never edit the same file. B depends only on the skeleton's public signatures.

---

## 12. Agent C — adversarial validation (after A+B integrate & build)

Sparse data; inconsistent logging; contradictory data; exact threshold boundaries (14/15 events,
13/14-day span, 1.5× and margin-3 dominance edges); tied risk windows; timezone & DST boundaries;
consent + decline paths; Minimal mode; bad-week path; repeated preparation; notification denial; app
closed/terminated; locked-device path where supported; prepared-vs-unprepared measurement; **no
unsupported causal language** (denylist scan); no automatic taper changes; accessibility XXL; Reduce
Motion; Release build.

---

## 13. Completion criteria

Platform feasibility documented (§0); RecoveryEngine deterministic & tested; no unsupported automation
promised; sparse/inconsistent data stay honest; preparation requires consent; the existing delay flow
is reused (no duplicated business logic); prepared-vs-unprepared is measurable; Debug **and** Release
build; all existing + new tests pass; the real flow verified on Simulator. Do **not** start
location/context-transition modelling. Do **not** create another strategy artifact. Stop after this
phase is implemented and verified.
