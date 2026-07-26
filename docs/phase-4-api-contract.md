# Phase 4 — Frozen Public API Contract (Daily Reflection — the loop-closer)

**Status:** FROZEN. Agreed before agent launch.
**Purpose:** Agent A builds the Reflection UI against state Agent B has not written yet. This is the interface they meet at. If an implementation disagrees with this file, the implementation is wrong.
**Change control:** orchestrator only.

Sources: plan §E-ter Step 4, section D "Daily Reflection" criteria, R-1c (Option A, iteration 3), ui-spec §8.5.

---

## Scope decisions (recorded)

Phase 4 = **Daily Reflection**, the taper-loop closer. Scope: **Core + behavioural offer.**

IN:
- Reflection screen: the day's actual count vs today's target, plus a "tomorrow's number" field prefilled from the curve.
- `DailyTargetRecord` persistence + `resolveTarget` + the **materialisation rule** (every rendered/summarised past-or-present day gets a persisted record).
- **Day-only overrides** (Option A): a reflection submission NEVER moves the anchor, in any direction.
- **Rewiring Today** (Phase 3 `TodayState`) to resolve its target via `resolveTarget` so tomorrow's Today shows the reflected target.
- The **consent-gated behavioural re-anchor offer** (fires on `actual > target` for ≥5 of the trailing 7 calendar days).

OUT (deferred): "Adjust baseline"/Settings (a second anchor writer needing a Settings surface that doesn't exist), Progress, Cravings, Export, sessions.

---

## The load-bearing rules (settled across three review passes — do not reinterpret)

1. **A reflection submission never writes `anchorValue`/`anchorDate`, in any direction.** For every submitted `T` (below/equal/above the curve), both remain byte-identical. Records `.reflectionConfirm` when `T == curveTarget(d+1)`, `.reflectionOverride` otherwise.
2. **An override applies to exactly one day.** After submitting any `T` for `d+1`, `resolveTarget(d+2) == curveTarget(d+2)`.
3. **`resolveTarget(x)` = persisted record for `x` if one exists, else `curveTarget(x)`.** It must NEVER extrapolate the anchor backwards; `x < anchorDate` with no record is a programming error (assert in debug), made unreachable by rule 4.
4. **Materialisation:** any past-or-present day that is rendered, summarised, or exported MUST have a `DailyTargetRecord` persisted at first materialisation, `source = .curveMaterialised`, immutable once written. Consequence: every day ≤ today has a record, so a later anchor move cannot change an already-rendered target.
5. **Exactly one anchor writer in this phase:** accepting the behavioural re-anchor offer. It requires explicit consent — surfacing the offer changes nothing; declining and ignoring both leave the plan untouched; an unanswered offer is never an implied yes.
6. Reflection prefills `curveTarget(d+1)` (via `reflectionPrefill`), never today's actual count. `T >= floorTarget` enforced; `anchorValue` can never become `0.0` via reflection.
7. Reflection is available once per calendar day and is skippable; skipping falls through to `curveTarget` for the next day.

---

## Agent B — Domain, reflection logic, persistence, Today rewiring

### B1. Domain additions — `Puffley/Domain/Taper/`

```swift
public enum DailyTargetSource: String, Codable, Sendable {
    case onboarding, curveMaterialised, reflectionConfirm, reflectionOverride, behaviouralReanchor
}

public struct DailyTargetRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date          // startOfDay
    public let value: Int
    public let source: DailyTargetSource
    public init(id: UUID = UUID(), date: Date, value: Int, source: DailyTargetSource)
}

extension TaperCurve {
    /// Named alias for curveTarget — the ONLY source the reflection field prefills from.
    public static func reflectionPrefill(for date: Date, plan: TaperPlan, calendar: Calendar = .current) -> Int

    /// Persisted record wins; else curveTarget. Never extrapolates backwards.
    public static func resolveTarget(on date: Date, plan: TaperPlan,
                                     records: [DailyTargetRecord], calendar: Calendar = .current) -> Int
}

extension TaperPlan {
    /// Immutable anchor update (behavioural re-anchor only). r/floor unchanged.
    public func withAnchor(value: Double, date: Date) -> TaperPlan
}

public enum ReflectionMath {
    /// Median of actual daily counts over the trailing 7 calendar days.
    public static func median7(dailyActuals: [Int]) -> Int
    /// True iff actual > resolvedTarget on >= 5 of the trailing 7 calendar days.
    public static func shouldOfferReanchor(trailing7: [(actual: Int, target: Int)]) -> Bool
}
```

`Domain/Taper/**` remains pure — no SwiftData, no SwiftUI.

### B2. Persistence — `Puffley/Features/Reflection/Persistence/`

```swift
public protocol DailyTargetStore: Sendable {
    func records() throws -> [DailyTargetRecord]
    func record(onDayOf date: Date, calendar: Calendar) throws -> DailyTargetRecord?
    func upsert(_ record: DailyTargetRecord, calendar: Calendar) throws   // one record per calendar day
    func reflectionDone(onDayOf date: Date, calendar: Calendar) throws -> Bool
}

public final class InMemoryDailyTargetStore: DailyTargetStore { public init() }
public final class SwiftDataDailyTargetStore: DailyTargetStore {
    public init(container: ModelContainer)
    public static func makeDefaultContainer() throws -> ModelContainer
}
```

- `@Model DailyTargetRecordModel` — all fields defaulted, no unique constraints, no relationships. Own container/file.
- **One record per calendar day.** `upsert` replaces the day's record. A `.curveMaterialised` record is immutable — `upsert` may replace it only with a reflection/behavioural record for a FUTURE day, never rewrite a past materialised day. (Materialisation writes today; reflection writes tomorrow.)

### B3. Plan-anchor update — `Puffley/Features/Onboarding/Persistence/`

The behavioural offer moves the anchor, which lives in `OnboardingRecord`. **Add one method** to `OnboardingStore` (and both conformances), preserving baseline/pace/isComplete:

```swift
func updatePlan(_ plan: TaperPlan) throws   // overwrites anchor fields only
```

This is the single sanctioned edit to a Phase 2 file. Do not change any other onboarding behaviour.

### B4. Reflection state — `Puffley/Features/Reflection/State/`

```swift
@MainActor @Observable
public final class ReflectionState {
    public init(plan: TaperPlan,
                puffStore: PuffStore,
                targetStore: DailyTargetStore,
                planStore: OnboardingStore,
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current)

    public private(set) var todayCount: Int
    public private(set) var todayTarget: Int
    public private(set) var todayContainsEstimates: Bool
    public var tomorrowTarget: Int              // prefilled via reflectionPrefill; user-adjustable, >= floorTarget
    public private(set) var alreadyReflectedToday: Bool
    public private(set) var reanchorOffer: ReanchorOffer?   // non-nil only when the behavioural condition holds

    public func submit() throws                 // persists tomorrow's DailyTargetRecord; NEVER moves the anchor
    public func acceptReanchor() throws         // the ONLY anchor writer: median7 anchor, anchorDate = tomorrow
    public func declineReanchor()               // dismiss for this presentation; no plan change (amendment A1)

    public static func preview(todayCount: Int = 8, todayTarget: Int = 12,
                               offer: Bool = false, alreadyReflected: Bool = false) -> ReflectionState
}

public struct ReanchorOffer: Equatable, Sendable {
    public let suggestedAnchor: Int   // median7(actual)
}
```

### B5. Today rewiring — `Puffley/Features/Tracking/State/TodayState.swift`  *(Phase 3 file, UN-FROZEN for Agent B only)*

`TodayState` must resolve its target via `TaperCurve.resolveTarget(on:plan:records:)` using a `DailyTargetStore`, and **materialise today's record** (`.curveMaterialised`) on first compute/log. Add a `DailyTargetStore` parameter to `TodayState.init` (the orchestrator wires the shared store). Preserve all existing Phase 3 behaviour and tests; the only change is target resolution + materialisation. Update the `preview` factory accordingly (inject an `InMemoryDailyTargetStore`).

---

## Agent A — Reflection UI  — `Puffley/Features/Reflection/Views|Components/`

```swift
public struct ReflectionView: View { public init(state: ReflectionState) }
```

Layout per ui-spec §8.5:
- Mascot `settled` greeting at top (reflection is a completed-day moment — this is one of the few screens the mascot IS allowed on; NOT evaluative, greeting only).
- Two stat tiles: today's actual vs today's target (`~` prefix when `todayContainsEstimates`).
- "Tomorrow's number" — a stepper/field bound to `state.tomorrowTarget`, prefilled, minimum `floorTarget`. A `footnote`: "Changes tomorrow only. Your plan stays the same."
- Primary CTA "Confirm" → `state.submit()`. Confirming the suggested value must be one tap.
- **Behavioural offer** (when `state.reanchorOffer != nil`): a calm, non-modal card — "Your plan is moving faster than you are. Reset the pace from where you are now?" with **[Reset pace]** (`state.acceptReanchor()`) and **[Not now]** (`state.declineReanchor()`). Never auto-applied.
- `alreadyReflectedToday`: a calm "You've reflected today" state, no second submission.

Constraints: no punitive copy; SE-safe pinned CTA (reuse the OnboardingScaffold/Today pattern — controls visible without scrolling on 375×667); Dynamic Type XXL; 320–440pt no clipping. Mascot only `settled`/`neutral`, never evaluative, never on a number.

---

## Orchestrator — navigation + wiring

- Adds the Today → Reflection entry ("Reflect on today") and presents `ReflectionView`. Owns a shared `SwiftDataDailyTargetStore` injected into BOTH `TodayState` and `ReflectionState`, plus a DEBUG `-showReflection` hook.
- On reflection submit/accept, refreshes Today so the reflected target shows.

---

## File ownership

| Path | Owner |
|---|---|
| `Puffley/Domain/Taper/**` (additions only) | B |
| `Puffley/Features/Reflection/{Models,State,Persistence}/**` | B |
| `Puffley/Features/Reflection/Views|Components/**` | A |
| `Puffley/Features/Tracking/State/TodayState.swift` (rewiring) | B *(un-frozen for B only)* |
| `Puffley/Features/Onboarding/Persistence/**` (add `updatePlan`) | B *(single sanctioned method)* |
| `PuffleyTests/Reflection/**`, `PuffleyTests/Today/**` (integration) | C |
| `PuffleyTests/Reflection/Domain/**` | B (own domain tests) |
| `Puffley/PuffleyApp.swift`, `Puffley.xcodeproj/**`, `docs/**` | orchestrator |
| everything else | frozen — read-only |

A owns only `Features/Reflection/Views|Components`. B owns everything else in the list. They share no file.

---

## Integration gate

1. Build + all prior tests (147) still pass.
2. `grep -rn "actualCount" Puffley/Features/Reflection` shows no assignment into the tomorrow-target field (prefill is `reflectionPrefill` only).
3. `grep -rn "import SwiftData" Puffley/Domain Puffley/Features/Reflection/Views Puffley/Features/Reflection/State` → zero.
4. `grep -rn "0.05\|0.10\|0.15" Puffley/Features/Reflection` → zero (rates via TaperPace).
5. Trajectory test: 180-day confirm-every-day → `resolveTarget(180) == curveTarget(180)` for B∈{20,60,200}×r∈{0.05,0.10,0.15}; and `target(84) < target(0)` strictly.
6. No historical `DailyTargetRecord` changes when the anchor moves (behavioural accept).
7. Reflection submission leaves `anchorValue`/`anchorDate` byte-identical for T below/equal/above curve.
8. Each agent's diff stays within its owned paths; `project.pbxproj` byte-identical across branches.
