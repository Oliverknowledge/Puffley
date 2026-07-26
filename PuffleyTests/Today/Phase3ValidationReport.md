# Phase 3 — Agent C Validation Report (Today: tests + visual)

Agent C, `phase3/tracking-tests`. Tests real, integrated Today UI (Agent A) +
tracking domain/persistence (Agent B), already merged into this branch's
base commit.

## Task 1 — Tests

New files, all under this agent's owned paths:

- `PuffleyTests/Today/Flow/TodayIntegrationTests.swift` (6 tests)
- `PuffleyTests/Today/Flow/TodayStatesAndBoundaryTests.swift` (3 tests)
- `PuffleyTests/Today/Flow/TodayRoutingTests.swift` (3 tests)
- `PuffleyTests/Today/Validation/TodayOverflowRegressionTests.swift` (4 tests)

**Result:** `xcodebuild test -scheme Puffley -destination "id=B560A561-4BC5-487A-BF9F-92FF4BDCB921"`

```
Test Suite 'All tests' passed at 2026-07-20 22:32:07.620.
	 Executed 147 tests, with 0 failures (0 unexpected) in 0.753 (0.789) seconds
** TEST SUCCEEDED **
```

147 = 131 pre-existing + 16 new. All prior suites (B's 28 domain tests
included) still pass unmodified.

### What's covered, and why it doesn't duplicate B

B's `PuffleyTests/Tracking/Domain/{TodayStateTests,PuffStoreTests}.swift`
already exhaustively covers `TodayState`'s logic against `InMemoryPuffStore`
and `PuffStore`'s contract against both store implementations directly. This
agent's tests deliberately sit one layer up or to the side of that:

- **`TodayIntegrationTests`** drives `TodayState` against the REAL
  `SwiftDataPuffStore` (the exact object `PuffleyApp.swift` constructs) —
  B's `TodayStateTests` never crosses the SwiftData mapping boundary through
  `TodayState`'s public API. Covers: one-tap (+1, count 1, not estimate),
  batch (+5, count 5, estimate), double-tap protection asserted as BOTH
  halves in one test (two rapid `logSingle()` calls give count 2 — not
  debounced — then a single `undo()` drops it back to 1), the full undo
  availability state machine (fresh/after-log/after-undo/after-clearUndo),
  persistence across a simulated relaunch through `TodayState` itself (new
  `SwiftDataPuffStore` + new `TodayState` over the SAME on-disk file — B's
  equivalent test round-trips the bare store, not `TodayState`), and the
  "unlogged day is a gap, not a stored zero row" contract clause verified
  against the real store.
- **`TodayStatesAndBoundaryTests`** drives `TodayState.preview(status:)` —
  the factory Agent A's `#Preview`s actually call — across all five states,
  asserting the FULL derived snapshot (`count`/`target`/`remaining`/
  `nextTarget`, cross-checked against a direct `TaperCurve.curveTarget`
  call), where B's `testPreviewProducesTheRequestedStatus` only asserts
  `status`. Also re-confirms the 80%-not-79% near-limit boundary specifically
  through `preview(status:count:target:)`'s override parameters, which B's
  boundary test (`testStatusThresholdsAtTarget100`, which IS the
  authoritative source for the underlying integer arithmetic) never
  exercises.
- **`TodayRoutingTests`** — see "Routing limitation" below.
- **`TodayOverflowRegressionTests`** — see "Structural overflow test" below.

### Routing — limitation, stated plainly

`RootRouter` (`Puffley/PuffleyApp.swift`) is orchestrator-owned; this agent
did not and may not edit that file. `resolve(using:)` is `private`, and
`start()`/`refresh()` only ever construct a real `SwiftDataOnboardingStore`
internally — there is no seam to inject a fake `OnboardingStore`, and the
`#if DEBUG` launch-argument hooks read the TEST process's own
`ProcessInfo.arguments`, which this test cannot override. **`RootRouter`
itself is therefore not reachable from a unit test without touching a file
this agent doesn't own.**

`TodayRoutingTests` instead drives the same DECISION `RootRouter.resolve(using:)`
makes, one level down, against `OnboardingStore.loadIsComplete()`/`loadPlan()`
— the real seam `RootRouter` reads — using the real `SwiftDataOnboardingStore`
+ `SwiftDataPuffStore` types. It proves the routing decision is correct at
the store level (incomplete → onboarding; complete + plan → Today built via
`TodayState(store: SwiftDataPuffStore, plan:)`); it does not exercise
`RootRouter`'s own switch statement. Flagging this gap rather than papering
over it.

### Structural overflow test — how it was made to actually catch the defect

`TodayOverflowRegressionTests` reuses `OnboardingCTAVisibilityTests`'
technique exactly (real `UIWindow` layout pass, measure the real `UIScrollView`
frame via `convert(_:to:nil)`, not offscreen `drawHierarchy`/width-only
`sizeThatFits`). `TodayView`'s `bottomControls` (undo pill + `+1`/`+5` +
"Add earlier today") is a non-flexible sibling pinned BELOW the `ScrollView`,
so `window.height - scrollView.frame.maxY` is the real slot allocated to it.
Floor used is 72pt (not the 44pt tap-target floor Phase 2 used) — pulled
directly from `LogButton.swift`'s `PuffleyButtonStyle(height: 72, ...)`,
which fixes both `+1` and `+5` at that literal height, so a slot narrower
than 72pt means the buttons are already being clipped, not just tight.

Ran across all 5 states (plus "normal, with undo pill" — 6 cases) on both
SE (375×667, matching `TodayView`'s own `#Preview`) and 17 Pro (402×781,
matching `OnboardingCTAVisibilityTests`' device box), plus Dynamic Type
`.xxxLarge` at SE.

**Proof the test can fail, since `TodayView` has no real pre-fix commit to
check out (unlike Phase 2's `PrivacyStepView`, which really did regress):**
`testTheMeasurementWouldFailIfLogButtonsWereBuriedInTheScrollRegion`
reconstructs, as a test-local stand-in (`BuriedLogButtonsLayout`, not
production code), the exact defect class `TodayView`'s own header comment
identifies — log buttons living INSIDE the `ScrollView` with nothing pinned
after it — and asserts the SAME measurement technique correctly reports
that shape as broken (slot < 72pt, by construction ~0pt, since the
`ScrollView` is the only child and fills the window). This is the same
"0pt by construction" fact `OnboardingCTAVisibilityTests` verified against
the real pre-fix `PrivacyStepView` at commit `c150d74`; here it's verified
against a reconstructed equivalent rather than real history, which is a
weaker but still genuine proof of sensitivity — stated plainly as the
limitation of this particular test.

**Limitation shared with Phase 2's technique:** SwiftUI doesn't materialize
`LogButton`/`TodayUndoPill`/`TertiaryButton` as individually findable
`UIView`s, so this measures the SLOT below the `ScrollView`, not the
buttons' own frames directly.

## Task 2 — Real simulator visual validation

Built and installed on both devices from this worktree
(`/tmp/puffley-dd-p3c`), launched with `-todayStatus <state>` (terminating
the app first each time — `simctl launch` on an already-running process does
NOT re-run `.task { root.start() }`, so a stale screenshot was caught and
discarded during this validation before recording results below).

**17 Pro (`06148137-2B68-4099-BFD7-33800AFC9000`) — all five states,
inspected via Read on the PNGs:**

| Screenshot | What I saw |
|---|---|
| `/tmp/p3c-shots/p3c-dev-empty.png` | "0 of 20 today", "20 left today", "Tomorrow: 20". No mascot, no undo pill (canUndo false for `.empty`, correct). Buttons + tertiary fully on-screen, well clear of the home indicator. |
| `/tmp/p3c-shots/p3c-dev-normal.png` | "5 of 20 today" (25%), "15 left today". Undo pill "Logged. / Undo" showing above the buttons — expected, since `PuffleyApp.swift`'s debug hook sets `canUndo: status != .empty`. No mascot, no colour change. |
| `/tmp/p3c-shots/p3c-dev-nearLimit.png` | "18 of 20 today" (90%, correctly above the 80% floor), footnote "Nearing today's number." in a muted grey (`inkTertiary`), NOT coloured/alarming. "2 left today". |
| `/tmp/p3c-shots/p3c-dev-atLimit.png` | "20 of 20 today", "That's today's number" (non-numeric, no "0 left" implying failure). No colour shift (atLimit ≠ overLimit — correct, colour only shifts strictly above target). |
| `/tmp/p3c-shots/p3c-dev-overLimit.png` | "23 of 20 today" in a muted clay/tan (`outcomeOver`) — NOT red. Single footnote line "Above today's number." in the same clay tone. No banner, no icon, no mascot, canvas background unchanged. "0 left today" (clamped, not "-3"). |

**SE (`B560A561-4BC5-487A-BF9F-92FF4BDCB921`) — empty, normal, overLimit:**

| Screenshot | What I saw |
|---|---|
| `/tmp/p3c-shots/p3c-se-empty.png` | Same content as 17 Pro's empty state. `+1`/`+5` and "Add earlier today" fully visible, no scrolling needed, no clipping at 375pt width. |
| `/tmp/p3c-shots/p3c-se-normal.png` | Undo pill + buttons all visible without scrolling on the smallest supported device. |
| `/tmp/p3c-shots/p3c-se-overLimit.png` | Same muted-clay treatment as 17 Pro, buttons still fully reachable without scrolling. |

**Across all 8 screenshots:** no mascot anywhere on Today (contract/ui-spec
§7 requirement), no punitive or shame copy, no horizontal clipping at either
device width, Dynamic Island/status bar and home indicator areas untouched,
count/target/remaining/next-target all legible, undo pill appears exactly
where the contract says it should.

**States/devices NOT captured:** `nearLimit` and `atLimit` were not
separately screenshotted on SE (only empty/normal/overLimit, per the task's
"at least the smallest for empty + overLimit + one mid state" instruction).
The structural overflow test (`TodayOverflowRegressionTests`) does cover
`nearLimit`/`atLimit` on SE structurally (button-row slot present), just not
via a visually-inspected screenshot.

## Deviations from contract/ui-spec found in A's or B's code

None found. Spot-checked against `docs/phase-3-api-contract.md` and
`docs/ui-spec.md` §8.4 while reading `TodayView.swift`/`TodayHeroBlock.swift`/
`TodayState.swift`/`SwiftDataPuffStore.swift`:

- `ui-spec.md` §8.4 mentions a "Start session" secondary control — the
  contract's "Scope decisions" section explicitly excludes sessions from
  Phase 3 ("Sessions are NOT in this phase"), and `TodayView` correctly has
  no session control. Not a defect: the contract is the authoritative,
  frozen source for this phase and explicitly overrides the older ui-spec
  line.
- Near-limit threshold verified as exact integer arithmetic
  (`5 * count >= 4 * target`) in `TodayState.swift:108`, matching contract
  B2 to the letter, including "fires at 80, not 79" (re-verified above via
  `preview(...)`, complementing B's direct-construction proof).
- No `import SwiftData` outside `Persistence/` (`SwiftDataPuffStore.swift`
  is the only file in `Tracking/` that imports it); no `PuffleyMascot`
  reference anywhere under `Puffley/Features/Today`; no hardcoded
  `0.05`/`0.10`/`0.15` literals under `Today`/`Tracking` — spot-checked by
  reading the files, consistent with the integration gate's own greps.

## Honest limitations of the overflow/visibility assertion

1. It measures the SLOT below the `ScrollView`, not the log buttons'
   individual frames — SwiftUI doesn't expose those as findable `UIView`s
   (see "Structural overflow test" above).
2. The "proof this test can fail" is a RECONSTRUCTED stand-in
   (`BuriedLogButtonsLayout`), not a real pre-fix commit — `TodayView` has
   never actually regressed this way, unlike Phase 2's `PrivacyStepView`. A
   reconstruction is weaker evidence than a real historical regression,
   though it does exercise the same measurement code path against the same
   class of defect the technique is meant to catch.
3. The 72pt floor assumes `LogButton`'s height stays a hardcoded constant;
   if a future change makes it dynamic-type-responsive (growing past 72pt),
   this floor would need to grow with it — it is not, and was never
   intended to be, a promise that 72pt is always sufficient, only that less
   than 72pt is never sufficient.
