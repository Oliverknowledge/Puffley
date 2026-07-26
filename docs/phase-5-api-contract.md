# Phase 5 — Frozen Public API Contract (Progress)

**Status:** FROZEN. Agreed before agent launch.
**Purpose:** Agent A builds the Progress UI (Swift Charts) against analytics Agent B has not written yet. This is the interface they meet at. If an implementation disagrees with this file, the implementation is wrong.
**Change control:** orchestrator only.

Sources: plan §Progress criteria + Step 5, ui-spec §8.6, R-3b (gaps vs logged zero), Principle 2 (estimate honesty), R7 (no streaks).

---

## Scope decisions (recorded)

Phase 5 = **Progress screen** only.

IN:
- Trend chart: 7–14 day actual-vs-target, **missing days as gaps** (never zero bars), hollow=estimated / filled=exact markers, under-target markers (only for days with entries).
- **Weekly change card** — "about N% fewer than last week", EstimateBadge, plus the `notEnoughHistory` and `noPriorData` (lastWeekTotal == 0) states. This is the "estimated percentage reduction".
- **Baseline comparison card** — "about N% below your starting point".
- **Trend classification** (improving / flat / worsening / insufficient) driving the data states.
- Chart **accessibility** description that communicates the trend WITHOUT relying on colour.
- Reflection outcomes are honoured: the target per day is `resolveTarget` (persisted override wins), so reflection-adjusted targets appear on the chart. Historical targets are preserved (never recomputed).

OUT (deferred — depend on unbuilt features): **average gap between sessions** (needs sessions, step 8) and **cravings delayed** (needs cravings, Phase 6). These plan "secondary metrics" are not built now. Also out: craving, AI, widgets, shortcuts, payments, accounts, networking, social.

---

## Load-bearing rules (settled — do not reinterpret)

1. **Missing day ≠ logged zero.** A day with no puff entries is a **gap**: not plotted, no marker, no connecting segment drawn *through* it, and **excluded from weekly totals**. `hasAnyEntries == false`. A logged day carries its real count (≥1 in Phase 5; the model supports 0 for future non-puff days). "No data" and "no puffs" are distinct claims.
2. **Weekly totals count only days with `hasAnyEntries == true`.**
3. **`lastWeekTotal == 0`** → the weekly-change card reads copy ("No puffs logged last week"), never `inf`/`NaN`/a percentage. **< 7 days of prior data** → "Not enough history yet".
4. **Estimates are honest.** A window containing any estimated entry renders its percentages with approximating language + `EstimateBadge`, never a bare precise integer. The estimate distinction on the chart is **shape (hollow vs filled), not colour**.
5. **Historical targets are preserved** — Progress reads `resolveTarget`/persisted records and never mutates any source record.
6. **No streaks** — the string "streak" appears nowhere in `Features/Progress`.
7. **Target line** projects ≤14 days forward and never reaches 0. **< 2 days of data** → empty state, not a degenerate one-point line.
8. **No mascot on Progress** (ui-spec §7 — it is banned near a consumption number).

---

## Agent B — Analytics & state — `Puffley/Features/Progress/{Models,State,Analytics}/`

### B1. Models — `Models/`

```swift
public struct ProgressDay: Identifiable, Equatable, Sendable {
    public let id: Date            // startOfDay (also the ordering key)
    public let date: Date          // startOfDay
    public let hasAnyEntries: Bool // false = gap; true = a logged day
    public let actual: Int         // 0 when hasAnyEntries == false; real count otherwise
    public let target: Int         // resolveTarget for the day (historical, preserved)
    public let containsEstimates: Bool
    public var isUnderTarget: Bool { hasAnyEntries && actual < target }
    public init(id: Date, date: Date, hasAnyEntries: Bool, actual: Int, target: Int, containsEstimates: Bool)
}

public enum WeeklyChange: Equatable, Sendable {
    case notEnoughHistory          // < 7 days of prior data
    case noPriorData               // lastWeekTotal == 0
    case change(percent: Int, isEstimate: Bool)   // signed; negative = fewer than last week
}

public struct BaselineComparison: Equatable, Sendable {
    public let baseline: Int
    public let recentAverage: Int  // mean actual over this week's logged days
    public let percentBelow: Int?  // nil when insufficient logged data; else signed (positive = below baseline)
    public let isEstimate: Bool
}

public enum ProgressTrend: Equatable, Sendable { case improving, flat, worsening, insufficient }

public struct ProgressReport: Equatable, Sendable {
    public let days: [ProgressDay]         // ordered oldest → newest; the window
    public let weeklyChange: WeeklyChange
    public let baseline: BaselineComparison
    public let trend: ProgressTrend
    public let hasEnoughForChart: Bool     // >= 2 logged days
    public let containsEstimates: Bool
    public let accessibilitySummary: String  // one sentence, colour-free, describing the trend + latest numbers
}
```

### B2. Analytics — `Analytics/` (PURE — no SwiftData, no SwiftUI)

```swift
public enum ProgressAnalytics {
    /// Deterministic. Builds the window [now-(windowDays-1) .. now] oldest→newest.
    /// Gaps for days with no entries; target per day via resolveTarget over `records`
    /// (falls back to curveTarget when a day has no record). Weekly totals and
    /// baseline comparison use logged days only. No source record is mutated.
    public static func report(entries: [PuffEntry],
                              records: [DailyTargetRecord],
                              plan: TaperPlan,
                              now: Date,
                              windowDays: Int = 14,
                              calendar: Calendar = .current) -> ProgressReport
}
```

Rules: baseline = `plan.anchorValue` rounded (the onboarding baseline). Trend from a first-half vs second-half mean of logged days (improving = later mean lower; needs ≥4 logged days else `.insufficient`). `accessibilitySummary` must state direction and the key numbers in words, never "green/red".

### B3. State — `State/`

```swift
@MainActor @Observable
public final class ProgressState {
    public init(puffStore: PuffStore, targetStore: DailyTargetStore, plan: TaperPlan,
                clock: @escaping () -> Date = Date.init, calendar: Calendar = .current)
    public private(set) var report: ProgressReport
    public func refresh()   // recompute from the stores

    /// Preview/test factory — no persistence. Agent A depends on this for every state.
    public static func preview(_ scenario: ProgressScenario) -> ProgressState
}

public enum ProgressScenario: Sendable {
    case empty, sparse, normal, improving, flat, worsening, previousWeekZero, largeCounts
}
```

`ProgressState` reads from the SAME `PuffStore`/`DailyTargetStore` Today and Reflection use (orchestrator injects them), so the chart reflects real logged data and reflection overrides. It never writes.

---

## Agent A — Progress UI & charts — `Puffley/Features/Progress/{Views,Components}/`

```swift
public struct ProgressView: View { public init(state: ProgressState) }
```

Layout per ui-spec §8.6:
- `title1` question: "Am I gradually vaping less?"
- **Chart card** (Swift Charts, `radiusLG`, ~260pt): actual-use line (`primaryBright`, 2pt) with point markers — **filled = exact, hollow = estimated** (shape, not colour). Target line (`inkTertiary`, 1.5pt dashed). Under-target days get a small `outcomeGood` dot beneath the axis (only when `isUnderTarget`). **Missing days render as a gap** — the line must break, never interpolate across them, never draw a zero-height bar. Legend below in `footnote` including the hollow-marker key.
- **Weekly change card**: `title1` "about N% fewer" + `footnote` "than last week" with `EstimateBadge` when estimated. `notEnoughHistory`/`noPriorData` render copy, never a number.
- **Baseline comparison card**: "about N% below your starting point" (or a calm insufficient-data line). **[Amendment B1 — extreme-value copy]** The *calculated* `percentBelow` is never capped or altered; only the wording changes at the extremes, via `BaselineComparisonCopy.headline(forPercentBelow:)`:
  - `0` → "About the same as your starting point"; `1...90` → "about N% below your starting point".
  - `> 90` (reduction nearing the 100% limit) → "More than 90% fewer than baseline".
  - `-1...-500` → "about N% above your starting point".
  - `< -500` (increase over 500%) → "Over K× your baseline", K = |pct| / 100 (e.g. −815 → "Over 8×", −620 → "Over 6×").
  The `EstimateBadge` is preserved in every case. Threshold boundaries are tested in `BaselineComparisonCopyTests`.
- **Data states** (drive the whole screen from `ProgressState.preview(...)`): empty, sparse, normal, improving, flat, worsening. Empty and <2-day show a calm empty state, not a chart.
- **Accessibility**: apply `report.accessibilitySummary` as the chart's `.accessibilityLabel`; the estimate and under-target distinctions must be conveyed in the accessibility output (shape/text), not colour alone.

Constraints: no mascot (grep zero in `Features/Progress`); no "streak"; no punitive colour (no red; over-target context uses `outcomeOver`, never alarm); calm copy; SE-safe (no clipping at 320–440pt; the chart scrolls or fits, the page body never scrolls horizontally); Dynamic Type XXL. Do NOT query stores or derive analytics in Views — consume `state.report` only.

---

## Orchestrator — navigation + wiring

Post-onboarding becomes a **TabView: Today · Progress** (Settings deferred). Today keeps its "Reflect on today" entry. Progress is built with the shared `PuffStore`/`DailyTargetStore`/plan. Adds a DEBUG `-progressScenario <empty|sparse|normal|improving|flat|worsening|previousWeekZero|largeCounts>` hook. Preserves onboarding/Today/Reflection routing.

---

## File ownership

| Path | Owner |
|---|---|
| `Puffley/Features/Progress/{Models,State,Analytics}/**` | B |
| `Puffley/Features/Progress/{Views,Components}/**` | A |
| `PuffleyTests/Progress/**` | C |
| `PuffleyTests/Progress/Domain/**` | B (own analytics tests) |
| `Puffley/PuffleyApp.swift`, `Puffley.xcodeproj/**`, `docs/**` | orchestrator |
| everything else | frozen — read-only |

A and B share no directory. B reads (never writes) `PuffStore`, `DailyTargetStore`, `TaperCurve`, `TaperPlan` — all frozen.

---

## Integration gate

1. Build + all prior tests (204) still pass.
2. `grep -rn "import SwiftData" Puffley/Features/Progress/Views Puffley/Features/Progress/Analytics` → zero.
3. `grep -rin "streak" Puffley/Features/Progress` → zero.
4. `grep -rn "PuffleyMascot" Puffley/Features/Progress` → zero.
5. `grep -rn "0.05\|0.10\|0.15" Puffley/Features/Progress` → zero.
6. Analytics is a pure function of its inputs (no bare `Date()`), and mutates no source record.
7. Gap ≠ logged-zero, weekly totals exclude gaps, `lastWeekTotal == 0` → copy not NaN, historical targets preserved — all covered by B's tests.
8. Each agent's diff stays in owned paths; `project.pbxproj` byte-identical across branches.
