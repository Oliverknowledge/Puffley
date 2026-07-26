# Phase 5 — Progress: Test & Visual Validation Report (Agent C)

Scope: `PuffleyTests/Progress/Flow/**`, `PuffleyTests/Progress/Validation/**`. Agent A (Views/Components) and Agent B (Models/State/Analytics, plus `PuffleyTests/Progress/Domain/**`) are complete and integrated; this report covers testing and simulator validation of the real, integrated app.

## 1. Tests added

| File | Tests | Focus |
|---|---|---|
| `PuffleyTests/Progress/Flow/ProgressStateIntegrationTests.swift` | 10 | `ProgressState` over real in-memory stores — the layer `ProgressAnalyticsTests` (B) doesn't reach, since B calls `ProgressAnalytics.report` directly. |
| `PuffleyTests/Progress/Flow/ProgressAccessibilitySummaryTests.swift` | 8 | `report.accessibilitySummary` content across all 8 scenarios — non-empty, colour-free, truthful (no fabricated numbers, correct trend words, estimate/no-prior-data copy). |
| `PuffleyTests/Progress/Validation/ProgressOverflowRegressionTests.swift` | 5 | Structural horizontal-overflow regression for `ProgressView`, real `UIWindow`, SE + 17 Pro + XXL Dynamic Type. |

**Total added: 23. Full suite: 245 tests, 0 failures (222 pre-existing + 23 new).**

```
xcodebuild test -project Puffley.xcodeproj -scheme Puffley -destination "id=06148137-2B68-4099-BFD7-33800AFC9000"
...
Test Suite 'All tests' passed at 2026-07-21 08:29:56.990.
	 Executed 245 tests, with 0 failures (0 unexpected) in 0.911 (0.988) seconds
** TEST SUCCEEDED **
```

### Why these tests and not duplicates of B's

`ProgressAnalyticsTests` (B) calls `ProgressAnalytics.report` as a pure function — the calendar, `now`, and `windowDays` are whatever the test passes in directly. `ProgressStateIntegrationTests` instead builds a real `ProgressState` (its designated initializer, not `.preview`, since `.preview` hardcodes `Calendar.current`/`Date()` — see that file's own header comment) over `InMemoryPuffStore`/`InMemoryDailyTargetStore`, and asserts the same load-bearing rules survive that extra layer: store reads, `refresh()`, and — the one B's tests structurally cannot prove — that `ProgressState` actually *threads the injected calendar through* to `ProgressAnalytics` rather than silently defaulting to `Calendar.current` internally (`testCalendarInjectionChangesDayBoundaryThroughProgressState`).

One test (`testWeeklyChangeOnlyCountsAnExplicitlyLoggedDayNeverABareGap`) had to take a different shape than the brief's "weekly totals exclude missing days" bullet implied. `ProgressState` fixes `windowDays` at the contract default (14) with no way to override it from a caller — B's equivalent Analytics test uses `windowDays: 16` to get a gap *and* two full computable weeks. With only 14 days total, any gap drops total logged days below the 14 both weeks need, so the result through `ProgressState` is always `.notEnoughHistory`, never a computable percentage that "excludes" the gap. What's provable, and is a real, additional assertion: the SAME day as a bare gap vs. an explicit `count: 0` entry flips the result from `.notEnoughHistory` to a computable `+133%` — proof that only an actual entry, never mere absence, satisfies "a logged day."

## 2. Real simulator visual validation

Build: `xcodebuild build -project Puffley.xcodeproj -scheme Puffley -destination "id=06148137-2B68-4099-BFD7-33800AFC9000" -derivedDataPath /tmp/puffley-dd-p5c` → **BUILD SUCCEEDED**. Installed on both devices (`06148137-2B68-4099-BFD7-33800AFC9000` = 17 Pro, `B560A561-4BC5-487A-BF9F-92FF4BDCB921` = Puffley-SE), launched with `-progressScenario <scenario>` (terminate before each relaunch), screenshotted, and inspected visually.

Captured: **all 8 scenarios on 17 Pro** (empty, sparse, normal, improving, flat, worsening, previousWeekZero, largeCounts) + **normal, largeCounts, empty on SE** + one `-todayStatus normal` shot on 17 Pro to inspect the real Today·Progress tab bar (see §2.6).

### 2.1 Gap vs. logged-zero — the #1 thing to verify

**Confirmed correct, and visually unambiguous.** `normal` (17 Pro): the actual line has a genuine, visible BREAK at the day-5 gap — two disconnected polylines (8 points, gap, 5 points; oldest-to-newest, matching the 8/gap/5 split the scenario's own comment describes), never interpolated across. Zoomed crop confirms the under-target dot row (the small teal dots along y=0) *also* skips the gap — it isn't drawn for the missing day either, correctly gated on `hasAnyEntries`.

`previousWeekZero` (17 Pro): the prior week (7 real `count: 0` entries) renders as a flat, fully CONNECTED line pinned at y=0, with no break — visually and structurally distinct from `normal`'s break. This is the exact distinction the contract's rule 1 requires and it reads correctly on screen: a break means "no data," a flat line at zero means "data, and it was zero."

### 2.2 Estimate marker shape (hollow vs. filled)

Confirmed by shape, not colour. `largeCounts` (all-estimated, 17 Pro + SE): every point on the line is a hollow ring. `normal`/`sparse`/`improving`/`worsening`/`flat` (none estimated): every point is a solid filled circle. Legend renders "Hollow = estimated" in `footnote` under both.

### 2.3 No mascot, no streak, no punitive colour

`improving`/`worsening`/`flat` screenshots: over-target ("worsening": "about 78% more … than last week") renders in the same neutral `inkPrimary` as the "fewer" case — no red, no alarm styling. No mascot visible in any of the 8 scenarios. Grep confirms structurally:
```
grep -rn "PuffleyMascot" Puffley/Features/Progress   -> zero hits
grep -rin "streak" Puffley/Features/Progress         -> zero hits
grep -rn "import SwiftData" Puffley/Features/Progress/Views Puffley/Features/Progress/Analytics -> zero hits
```
`grep -rn "0.05\|0.10\|0.15" Puffley/Features/Progress` has one hit — `ProgressChartCard.swift:206`, `.shadow(color: Color.black.opacity(0.05), ...)`. Verified this is card-chrome shadow opacity (matching the shadow treatment other cards in the design system use), not a hardcoded taper rate leaking into the UI — a false positive on the grep pattern, not a rule-5 violation.

### 2.4 Weekly-change / baseline card copy states — no NaN/inf

- `normal`: "Not enough history yet" (correct — see §1's explanation of why 14-day-window + any gap always lands here) / baseline "about 35% below your starting point".
- `previousWeekZero`: "No puffs logged last week" (never a percentage) / baseline "about 40% below your starting point".
- `empty`: both cards read calm copy ("Not enough history yet" / "Not enough recent data yet"), zero chart, "Log a few days to see your trend".
- No `NaN`/`inf`/`%` fabricated anywhere across all 8 scenarios.

### 2.5 largeCounts under-target dots

Confirmed no visual distortion — but not for the reason "distortion is avoided by clever layout." `largeCounts` sets `anchorValue: 20` against `count: 180+i`, so every logged day is *over* target; `underTargetDays` is empty, so **zero** dots render below the axis at all. The orchestrator's flagged concern (dots distorting the actual/target lines) doesn't arise in this scenario because there's nothing to draw — the check is real but this specific scenario can't exercise the "dots present + large scale" case together (see Limitations).

### 2.6 SE fit / tab bar

`se-normal.png`, `se-largeCounts.png`: chart card and both text cards render full-width with normal margins, no horizontal clipping, content scrolls (largeCounts's baseline card is naturally near the fold, reachable by scroll). `se-empty.png`: identical, no clipping.

Real Today·Progress tab bar, reached via the actual navigation path (`-todayStatus normal` → `RootTabView`, not the `-progressScenario` debug shortcut which renders bare `ProgressView`): confirmed present, both "Today" and "Progress" tab items visible with correct icons (see Limitations — could not tap into the Progress tab itself, since `simctl` has no tap primitive).

## 3. Defects found

**None.** Both agents' work matches the contract on every rule this agent could verify: gap-vs-logged-zero (structurally and visually), weekly-total exclusion, `noPriorData`/`notEnoughHistory` copy, historical target preservation across `refresh()`, estimate honesty (shape + copy), no mascot/streak/red, and SE/XXL fit.

## 4. Scenarios/devices not inspected

- Not screenshotted: `sparse`/`improving`/`flat`/`worsening`/`previousWeekZero` on SE, and `previousWeekZero`/`sparse`/`empty`/etc. on SE beyond the three captured. The two mandatory data-rich scenarios (normal, largeCounts) plus empty were captured on SE; the rest were only inspected on 17 Pro. Risk is low — `ProgressOverflowRegressionTests` covers all 8 scenarios structurally on SE (§overflow tests below), so the untaken screenshots are backed by an automated check even without a human-eye pass.
- Could not reach the Progress tab through the real `RootTabView` navigation for a screenshot (no tap primitive in `simctl`) — only confirmed the tab bar itself renders correctly with both items from the Today side. The `-progressScenario` debug hook (used for every scenario screenshot above) renders `ProgressView` standalone, without the tab bar, so none of the scenario screenshots show the real tab-bar chrome around the content.
- Dynamic Type XXL was not screenshotted (only asserted structurally via `ProgressOverflowRegressionTests`) — no simulator command was run with `-progressScenario` plus a Dynamic Type override, since the DEBUG hook doesn't expose one.

## 5. Honest limitations of the automated assertions

- **Overflow test technique**: walks every laid-out, visible `UIView` in a real `UIWindow` and checks its frame (in window coordinates) against `[0, window width]`. This is a different technique from `TodayOverflowRegressionTests`/`ReflectionOverflowRegressionTests` (which measure a *pinned-control slot height* — not applicable here, since `ProgressView` has no pinned control) and deliberately different from `GalleryOverflowVerificationTests`'s `sizeThatFits`-width-only technique, which asks the root view for its *ideal* width rather than measuring what's actually laid out and rendered. The chosen technique is proven to catch the target defect class: `testTheMeasurementWouldFailIfACardWereOversized` reconstructs the Phase-1 Gallery defect shape locally (a 900pt-wide child in a `VStack` in a vertical `ScrollView`) and asserts the measurement reports it as overflowing — it does. Known gap: this only catches views SwiftUI actually materializes as `UIView`s with non-zero bounds; a hypothetical defect expressed purely via `Canvas`/`Chart` internal drawing outside its container's declared bounds could in principle slip past. Swift Charts' `Chart` itself is a single measurable view here, so its own oversizing would still be caught, but a mark drawn outside the chart's own bounds (a plotting bug rather than a layout bug) would not be.
- **Accessibility test**: `ProgressAccessibilitySummaryTests` checks the *content* of `report.accessibilitySummary` (non-empty, colour-word-free, truthful per scenario) — it does not verify that `ProgressChartCard` actually applies this string as `.accessibilityLabel` on the chart (that wiring lives in `Views/`, Agent A's owned code, out of this agent's file ownership). Confirmed by reading `ProgressChartCard.swift` (not by an owned test) that `.accessibilityLabel(accessibilitySummary)` is applied.
- **Integration test's window fixed at 14 days**: as explained in §1, `ProgressState` doesn't expose `windowDays`, so several rules that are cleanly demonstrable at the pure-Analytics layer with a wider window (B's 16-day test) can only be demonstrated qualitatively (the gap-vs-explicit-zero flip) through `ProgressState`, not with the exact same "excluded from an otherwise-computable total" shape B's test achieves.

## 6. Deviations from the contract found in A's or B's code

**None found.** `ProgressState.preview` hardcoding `Calendar.current`/`Date()` internally (noted in the orchestrator's brief as a possible finding) is not a contract violation — the contract only requires the *designated initializer* to accept `clock`/`calendar` (which it does, and `ProgressStateIntegrationTests` exercises that), and `.preview` is explicitly documented in that file as "Preview/test factory — no persistence," not a place the contract asks for calendar injection.
