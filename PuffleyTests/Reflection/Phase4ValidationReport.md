# Phase 4 — Agent C Validation Report (Reflection tests + visual validation)

**Scope owned:** `PuffleyTests/Reflection/Flow/**`, `PuffleyTests/Reflection/Validation/**`, this file. No production code touched.

## Test suite

`xcodebuild test -project Puffley.xcodeproj -scheme Puffley -destination 'id=06148137-2B68-4099-BFD7-33800AFC9000' -derivedDataPath /tmp/puffley-dd-p4c`

```
Test Suite 'All tests' passed at 2026-07-21 00:02:02.893.
	 Executed 204 tests, with 0 failures (0 unexpected) in 0.783 (0.847) seconds
** TEST SUCCEEDED **
```

204 = 187 pre-existing + 17 new (all in files this agent owns). No pre-existing test was edited.

New files:
- `PuffleyTests/Reflection/Flow/ReflectionLoopIntegrationTests.swift` (3 tests)
- `PuffleyTests/Reflection/Flow/ReflectionBehaviouralOfferIntegrationTests.swift` (4 tests)
- `PuffleyTests/Reflection/Validation/ReflectionStatePreviewStateTests.swift` (5 tests)
- `PuffleyTests/Reflection/Validation/ReflectionOverflowRegressionTests.swift` (5 tests)

Integration gate greps re-run directly (all pass, zero matches):
```
grep -rn "actualCount" Puffley/Features/Reflection            -> (no matches)
grep -rn "import SwiftData" Puffley/Domain Puffley/Features/Reflection/Views Puffley/Features/Reflection/State -> (no matches)
grep -rn "0.05\|0.10\|0.15" Puffley/Features/Reflection       -> (no matches)
```

## What each new file proves, and why it's not a duplicate of B's domain suite

**`ReflectionLoopIntegrationTests`** — THE Phase-4 acceptance criterion. B's `ReflectionStateTests` proves rules 1/2 by reading `targetStore`/`planStore` directly after `submit()`; it never constructs a second `TodayState` over the same shared stores. This file does exactly that: submits an override for tomorrow via `ReflectionState`, then builds tomorrow's `TodayState` fresh (new instance, clock advanced one day, same `puffStore`/`targetStore`, plan re-read from `planStore`) and asserts `snapshot.target == override`; then does the same for the day after and asserts it's back on the curve. Also reproves rule 1 ("confirm is a no-op") with Today already materialised, and proves the same-day half of "reflected target visible on Today": `snapshot.nextTarget` updates the moment `today.refresh()` is called after `submit()` — the exact call `RootRouter.refresh()` (triggered by `TodayContainerView`'s `.sheet(onDismiss:)`) makes.

Honest limitation, stated in the file: `TodayContainerView` itself (button tap → `makeReflection()` → sheet → dismiss → `onReflected()`) is not reachable from a unit test without editing `Puffley/PuffleyApp.swift`, which is forbidden and orchestrator-owned. What's proven instead is that `RootRouter.refresh()`'s entire effect — reconstructing `TodayState` from the shared stores — picks up the reflected value, both same-day (`nextTarget`) and next-day (`target`). I also found, while writing this, that `TodaySnapshot.nextTarget` is not currently rendered anywhere in `TodayView` (`grep -rn "nextTarget" Puffley/Features/Tracking` only matches `TodayState.swift`/`TodaySnapshot.swift`) — not a Phase 4 defect (the field and its absence from the UI both predate Phase 4, and neither the Phase 3 nor Phase 4 contract requires Today to display a "tomorrow" preview), but worth knowing: the data-layer loop closes immediately: the on-screen loop closes only at the next calendar day, which today's contract's own trajectory language ("tomorrow's Today shows the reflected target") already implies is the intended cadence.

**`ReflectionBehaviouralOfferIntegrationTests`** — the offer/consent/S8 triad, at integration level. Two differences from B's `ReflectionStateTests` offer tests: (1) the S8 past-day check materialises the past day through a real `TodayState` (`targetStore.materialise` via `TodayState.compute`), not a hand-built `DailyTargetRecord` — proving the property over the actual materialisation path, not a stand-in for it; (2) it pairs `ReflectionState` with a `TodayState` over the same stores, matching `RootRouter.makeReflectionState()`'s real wiring.

**Real finding — not fixed, per instructions (no production edits):** `testDeclineDoesNotSurviveAFreshReflectionStateAcrossASheetReopen` demonstrates that `ReflectionState.suppressedUntil` is per-instance, in-memory state, and `RootRouter.makeReflectionState()` builds a brand-new `ReflectionState` every time the user taps "Reflect on today" (`TodayContainerView`'s button closure calls `makeReflection()` fresh, not a cached reference). Contract rule 5 / acceptance criteria promise the decline suppresses the offer "for 7 days." In the actually-wired app, it only survives for the lifetime of the sheet the user declined it in — close the sheet and reopen Reflection (even seconds later, same session, same calendar day) and the offer resurfaces. `ReflectionState.swift`'s own header comment on `suppressedUntil` already flags this as "a contract ambiguity, not resolved unilaterally here" — this test makes the gap concrete, reproducible, and green (it asserts the ACTUAL behaviour, i.e. it documents the gap rather than failing on it, since fixing it is out of my scope). B's domain suite could not have caught this: every one of its offer tests uses a single `ReflectionState` instance, so per-instance-scoped suppression state is invisible from inside that suite. **Recommend the orchestrator decide**: either persist `suppressedUntil` somewhere durable (a small addition to `DailyTargetStore` or a new tiny store), or accept the weaker in-session-only semantics and correct the acceptance-criteria wording — but this is a product decision, not mine to make unilaterally.

**`ReflectionStatePreviewStateTests`** — the five/■ UI states the task asked for, via `ReflectionState.preview(...)`: normal (no offer, not reflected), offer (offer present, not reflected), already-reflected (flag set, offer never also present), plus the prefill identity (reproduces `preview()`'s own plan construction rather than a guessed literal, so it actually exercises rule 6 on the preview factory itself, not just on production `ReflectionState`).

**`ReflectionOverflowRegressionTests`** — same real-`UIWindow`/window-coordinate technique as `TodayOverflowRegressionTests`/`OnboardingCTAVisibilityTests` (not offscreen `drawHierarchy`, not width-only `sizeThatFits`). Floor is 56pt, pulled from `PrimaryButton.swift`'s `PuffleyButtonStyle(height: 56, ...)` — the same "real invariant from the button's own implementation" convention the Today file used with LogButton's 72pt. Confirm slot checked for normal + offer states (offer is the interesting case: it inserts an entire extra `BaseCard` above the pinned CTA) on both SE and 17 Pro, plus SE at `.xxxLarge` Dynamic Type. The already-reflected state (no Confirm at all) gets a different assertion — its `ScrollView` must not collapse to a near-zero frame at XXL/SE. **Proof the assertion can actually fail:** `testTheMeasurementWouldFailIfConfirmWereBuriedInTheScrollRegion` reconstructs the pre-fix shape locally (Confirm inside the `ScrollView`, nothing pinned below it) and asserts the technique correctly reports a ~0pt slot — this passed, confirming the regression tests above are not vacuous.

## Real-simulator visual validation

Build: `xcodebuild build -project Puffley.xcodeproj -scheme Puffley -destination 'id=06148137-2B68-4099-BFD7-33800AFC9000' -derivedDataPath /tmp/puffley-dd-p4c` (same build the test run above produced — `Build/Products/Debug-iphonesimulator/Puffley.app`).

Installed on both devices (`xcrun simctl install`), then for each variant: `terminate` (never relaunch over a live process — it does not re-trigger `.task`/`start`), `launch ... -showReflection <variant>`, `simctl io screenshot`.

Screenshots inspected, with what was actually seen (not assumed):

| Device | Variant | Path | What I saw |
|---|---|---|---|
| 17 Pro | normal | `/tmp/p4c-dev-normal.png` | Speech bubble "How did today go?", `.settled` mascot (sleepy-cloud face, closed eyes) directly under it, NOT adjacent to any number. Two stat tiles: "Today" 8, "Today's target" 12. "Tomorrow's number" card: stepper at 12, "Suggested: 12", "Changes tomorrow only. Your plan stays the same." Confirm (filled green) pinned at the very bottom, fully visible, no scrolling needed. No red/warning colour anywhere. |
| 17 Pro | offer | `/tmp/p4c-dev-offer.png` | Same greeting/mascot/stat tiles as normal, PLUS a calm white card: "Your plan is moving faster than you are. Reset the pace from where you are now?" with "Not now" (text) and "Reset pace" (bordered) side by side — non-modal, sits inline in the scroll content, not a sheet/alert. Tomorrow's-number card and Confirm both still fully visible below it — the extra card does not push Confirm off-screen on this device. |
| 17 Pro | reflected | `/tmp/p4c-dev-reflected.png` | Greeting/mascot unchanged. Single card: "You've reflected today" (bold) / "Come back tomorrow to set the next number." (muted). No stat tiles, no tomorrow control, no Confirm — matches "no second submission control." Large empty space below — acceptable, not a defect (nothing else needs to be there). |
| SE | normal | `/tmp/p4c-se-normal.png` | Identical content to 17 Pro's normal state, laid out for the narrower/shorter frame. Confirm fully visible at the bottom without scrolling. All text legible, no clipping. |
| SE | offer | `/tmp/p4c-se-offer.png` | Greeting, mascot, both stat tiles, and the full offer card ("Your plan is moving faster than you are..." / Not now / Reset pace) all visible. Below the offer card, "Tomorrow's number" is visible only as its header label — the stepper row, "Suggested: 12," and the footnote are cut off by the bottom of the screen. **This is the scrollable-content design working as intended, not a defect**: `ReflectionView`'s own header comment states the scrollable region is allowed to exceed the viewport and the pinned CTA is the only thing guaranteed always-visible. Confirm IS fully visible and reachable with zero scrolling — the load-bearing requirement — and the cut-off stepper is one scroll-swipe away inside a real `ScrollView`. Recorded here so it isn't mistaken for a screenshot artifact; `ReflectionOverflowRegressionTests` above asserts the load-bearing half (Confirm's slot) structurally, at exactly this device size, for exactly this state. |
| SE | reflected | `/tmp/p4c-se-reflected.png` | Same calm terminal card as 17 Pro's reflected state, comfortably fits with room to spare. |

Devices/variants NOT independently screenshotted: none of the requested combinations were skipped — all three variants were captured on 17 Pro, and normal/offer/reflected were all captured on SE (task asked for at least normal+offer on SE; reflected was captured too for completeness).

Cross-checked against the four load-bearing visual requirements, for every screenshot above:
- Mascot is `.settled` (the sleepy/content cloud face), greeting-only, never in the same tile/row as a number — confirmed, `ReflectionStatsRow` is visually and structurally separate from the mascot in every variant.
- No punitive/shame copy anywhere; the behavioural offer reads calm and sits inline (non-modal) rather than as an interrupting sheet/alert.
- Confirm visible without scrolling on SE in both states that have it (normal, offer).
- Stat tiles, tomorrow stepper, and "Changes tomorrow only" line are legible everywhere they're on-screen; no clipping or safe-area intrusion observed on any screenshot.

## Deviations from the contract / rules 1–7 found in A's or B's code

None found in the implementation itself. The one deviation found is the decline-suppression gap described above under `ReflectionBehaviouralOfferIntegrationTests` — it's a scoping/wiring gap between `ReflectionState`'s per-instance suppression and `RootRouter`'s per-tap instance construction, not a violation of rules 1–7 (which govern the anchor-writing rules, not suppression duration). Everything else — the anchor byte-identity rule, the one-day-only override, the materialisation/resolveTarget chain, the reflectionPrefill source, the floor clamp, the behavioural trigger threshold — held up under integration-level re-testing with real, shared, production stores.

## Honest limitations of the loop/overflow assertions

- The loop-closing tests drive `TodayState`/`ReflectionState` directly with injected clocks and shared in-memory stores — the same pairing `RootRouter` builds, but not `RootRouter`/`TodayContainerView` themselves (which use `Date.init` and are DEBUG-hook/SwiftUI-only, not unit-testable without editing orchestrator-owned files). Cross-day advancement through the literal `PuffleyApp.swift` types was not exercised; the shared-store equivalent was, per the task's own fallback instruction.
- The overflow regression tests measure the `ScrollView`'s allocated frame, not individual button pixels — same documented limitation as the Today/Onboarding files, because SwiftUI does not materialize `PrimaryButton`/`ReanchorOfferCard`/etc. as individually findable `UIView`s. The "proof it can fail" test (`testTheMeasurementWouldFailIfConfirmWereBuriedInTheScrollRegion`) is the mitigation for that: it shows the technique reports a real ~0pt slot on a deliberately-broken stand-in, so a genuine regression in the real view would be caught the same way.
- Visual validation covers 5 of 6 requested device×variant screenshots plus a bonus (SE reflected); all requested combinations were captured. It does not exercise interaction (tapping Confirm/Reset pace/Not now on-device) — `simctl` has no tap primitive, matching the same limitation recorded in the Phase 2/3 validation reports this one follows the convention of.
