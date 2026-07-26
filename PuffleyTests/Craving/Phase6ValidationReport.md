# Phase 6 — Craving Flow: Test & Visual Validation Report (Agent C)

## Scope

Owned: `PuffleyTests/Craving/Flow/**`, `PuffleyTests/Craving/Validation/**`, this file.
Not owned / not touched: `PuffleyTests/Craving/Domain/**` (Agent B's 32 tests), any `Puffley/**` production code, `Puffley.xcodeproj/**`, `docs/**`.

## Files created

- `PuffleyTests/Craving/Flow/CravingFlowIntegrationTests.swift` — 9 tests
- `PuffleyTests/Craving/Validation/CravingOverflowRegressionTests.swift` — 4 tests
- `PuffleyTests/Craving/Phase6ValidationReport.md` — this file

## Test results

```
xcodebuild test -scheme Puffley -destination 'platform=iOS Simulator,id=B560A561-4BC5-487A-BF9F-92FF4BDCB921'
...
Test Suite 'PuffleyTests.xctest' passed at 2026-07-21 10:07:53.643.
     Executed 296 tests, with 0 failures (0 unexpected) in 0.924 (1.002) seconds
Test Suite 'All tests' passed at 2026-07-21 10:07:53.643.
     Executed 296 tests, with 0 failures (0 unexpected) in 0.924 (1.003) seconds
** TEST SUCCEEDED **
```

296 = 283 pre-existing + 13 new (9 flow + 4 validation). All pre-existing tests still pass; nothing in my diff touches production code.

## What the new tests cover, and why they don't duplicate Agent B's

B's `CravingStateTests`/`DelayTimerTests`/`CravingStoreTests` (32 tests) prove each `CravingState`/`DelayTimer`/`CravingStore` method correct in isolation, each against a single fixed reference instant. My `CravingFlowIntegrationTests` deliberately chains steps the way `CravingFlowView` actually drives them, and reaches paths B's per-method tests don't:

- **Full phase machine, one continuous walk**: pickDuration → `start()` → tick at 7/15 min (still timing) → tick at 15/15 (flips to outcome) → `record(.resisted)`, asserting the FINAL persisted `Craving` (delayMinutes, startedAt, endedAt, outcome) in one pass, not just each transition individually.
- **Backgrounding carried through to a persisted outcome**: B proves the phase flips after a backgrounded-then-returned tick; I carry that same scenario one step further into `record()`, checking the persisted `Craving` a real background-then-return session would leave behind.
- **`endEarly()` → `record()` sequencing**: proves `outcome` transitions from `nil` to a real value ONLY at `record()`, never as a side effect of `endEarly()` — B's test only checks the state right after `endEarly()`.
- **`dismissWithoutOutcome()` from the REAL point the contract describes it firing** — the outcome prompt, after the timer has already completed — rather than right after `start()` (B's version). **This surfaced a real finding, detailed below.**
- **Last-used duration across THREE chained relaunches** (not one hop), proving it tracks the most recent `start()`, not just "was ever started once."
- **Structural non-punitive proof**: an exhaustive switch over `CravingOutcome` (a compile-time guarantee — a third case or a severity field would fail the BUILD, not just a runtime assertion) plus a parity test that runs the identical `start()`→`record()` sequence for both outcomes and checks the persisted shape is symmetric in everything except the outcome value.
- **Notification denial with the REAL `NoopNotificationScheduler`** (not just a tracking spy) through the `endEarly()` exit path, plus a spy-based test confirming calls are attempted (auth requested, scheduled, cancelled) without ever blocking the synchronous phase transitions.

## Finding: `endedAt` is not always stamped on natural timer completion

`testDismissWithoutOutcomeAfterNaturalTimerCompletionLeavesOutcomeNil` (in `CravingFlowIntegrationTests.swift`) surfaced this while writing the "dismiss from the real point in the flow" test — not a test-writing mistake, a genuine behavior gap:

- `CravingState.tick()` (`Puffley/Features/Craving/State/CravingState.swift:60-67`), on reaching completion, only flips local `phase`/`isComplete` — it never calls `store.update(_:)`.
- `dismissWithoutOutcome()` (same file, `:88-91`) never calls `store.update(_:)` either.
- So: **timer completes naturally → user dismisses without tapping either outcome button → the persisted `Craving.endedAt` stays `nil` forever**, even though the full wall-clock delay genuinely elapsed.
- Contrast with `endEarly()` (`:69-76`), which DOES call `store.update(_:)` immediately, so dismissing after an *early* end correctly has `endedAt` set.
- `Craving.swift`'s own doc comment describes the field as `// completion or early end` — only the "early end" half is actually persisted for the dismiss-without-outcome path; "completion" only gets stamped if the user goes on to tap an outcome button (`record()` backfills `endedAt` if still nil).

This doesn't violate any of the seven load-bearing rules or the acceptance criteria as written (rule 4 only requires `outcome == nil`, says nothing about `endedAt`), so I did not treat it as a build-blocking defect and did not touch `CravingState.swift` (not an owned path — "report defects, don't fix"). But it's a real inconsistency worth the team lead's attention before any future feature (e.g. an "average delay length" Progress metric) relies on `endedAt` meaning "the delay interaction ended," since right now it silently doesn't for this one path. Test asserts the CURRENT actual behavior (`endedAt == nil`), with the finding documented directly above the test in the source file.

## Overflow/no-scroll regression technique

`TodayOverflowRegressionTests`/`ReflectionOverflowRegressionTests`/`OnboardingCTAVisibilityTests` all locate a `ScrollView` and measure the slot below it — but `PickDurationView`/`DelayTimerView`/`OutcomeView` contain **no `ScrollView` at all** (by design — full-screen, no-scroll). Confirmed via a throwaway diagnostic (run against the real code, not shipped) that a laid-out `_UIHostingView` for these screens has **zero findable subviews** — same "SwiftUI draws directly onto the layer" limitation the other files' header comments already document, but here there isn't even a `UIScrollView` to fall back to.

Technique used instead, verified empirically before committing to it: a DETACHED `UIHostingController.sizeThatFits(in: CGSize(width: deviceWidth, height: .greatestFiniteMagnitude))`. For this specific shape (`VStack` whose only flexible children are `Spacer()`, no `ScrollView` anywhere), this reliably reports the natural MINIMUM height — every `Spacer` collapses to its `minLength`, every fixed/intrinsic child reports its real size. Verified against a deliberately bloated stand-in (10 stacked title-sized `Text` rows + two buttons) that the technique correctly reports overflow (799pt natural height vs SE's 667pt) — proving the assertion can actually fail, same standard the other Phase 3/4/5 files hold themselves to (`testTheMeasurementWouldFailForATallerThanScreenStandIn`, passing).

Real measured results, current code, both devices — all three screens fit comfortably:

| Screen | Natural height @ 375pt | SE (667pt) | 17 Pro (781pt) |
|---|---|---|---|
| pickDuration | 471.5pt | fits, 195.5pt to spare | fits |
| timing | 579.5pt | fits, 87.5pt to spare | fits |
| outcome | 325.5pt | fits, 341.5pt to spare | fits |

## Finding: Dynamic Type XXL doesn't actually change any craving-screen text size

Requested per the task ("Dynamic Type XXL vertical fit at SE for each phase") and implemented (`testEveryCravingScreenFitsWithoutScrollingOnSEAtXXLDynamicType`), but it's honest to report what it actually exercises: `Typo`'s tokens (`title1`, `callout`, `buttonLabel`, `heroNumeral` — `DesignSystem/Typography.swift`, frozen, Phase 1, not owned by this phase) are all `Font.system(size:weight:design:)` — FIXED point sizes. Verified directly with a throwaway probe: a `Text` built with that exact font construction reports an IDENTICAL `sizeThatFits` height under `.environment(\.dynamicTypeSize, .xxxLarge)` as under the default. Fixed-size `Font.system(size:)` doesn't participate in SwiftUI's Dynamic Type scaling (unlike semantic text styles like `.title`/`.body`, which I confirmed DO scale under the same probe — 101.5pt → 164.0pt for the same string). So my XXL test exercises the real layout code path and would genuinely fail if a screen's structure broke under the environment override, but it cannot exercise actual text growth — every craving screen measures identically at `.xxxLarge` as at the default. This is a pre-existing property of the frozen typography tokens, not something Agent A introduced in Phase 6, and — since every other phase's screens use the same `Typo` tokens — likely means every other phase's "Dynamic Type XXL" test has the same blind spot. Flagged rather than silently assumed to be real coverage; documented in the test file itself (`CravingOverflowRegressionTests.swift`, above the XXL test).

## Real simulator visual validation

Built (`xcodebuild build`, Debug, `-derivedDataPath /tmp/puffley-dd-p6c`), installed on both simulators, launched with `-cravingPhase <phase>` (terminating between relaunches), screenshotted, and **read** every PNG — not offscreen snapshots.

Devices: iPhone 17 Pro (`06148137-2B68-4099-BFD7-33800AFC9000`), Puffley-SE (`B560A561-4BC5-487A-BF9F-92FF4BDCB921`). All 3 phases captured on BOTH devices (6 screenshots total, all inspected):
`/tmp/p6c-17pro-pickDuration.png`, `/tmp/p6c-17pro-timing.png`, `/tmp/p6c-17pro-outcome.png`, `/tmp/p6c-se-pickDuration.png`, `/tmp/p6c-se-timing.png`, `/tmp/p6c-se-outcome.png`.

**outcome screen (the #1 check) — PASSES cleanly on both devices.** "It passed" and "I vaped" are visually equal size and weight (both full-width, same height, same corner radius, same font weight). No red anywhere. No ✗/⚠/glyph of any kind. No mascot. No message or follow-up UI. The whole screen reads as two calm, symmetric choices — genuinely neutral, not "success vs. failure" styled. "It passed" uses the filled `primary` teal treatment, "I vaped" the outlined `surface`/teal-label treatment — the same visual hierarchy pattern (filled-primary + outlined-secondary) used elsewhere in the app for ANY two-choice screen, not something invented to differentiate this outcome. Confirmed on SE too, no clipping, both buttons and the heading fully visible without scrolling.

**timing screen — matches spec on both devices.** Mascot renders in the `.attentive` pose (a small, calm-faced cloud) directly below the countdown ring, exactly as required, and nowhere else. Countdown ("04:59" at capture time) is genuinely monospaced-digit, sits centered inside a static 4pt-stroke ring on the `accentTint` peach/orange wash. "I'm done waiting" is a plain white/outlined secondary button with teal label text — calm, not destructive-styled (no red, no warning triangle, no bold "Cancel"/"Stop" framing). Copy ("This will pass. Just sit with it a little longer.") is steady, not alarmist.

**pickDuration screen — matches spec on both devices.** All four duration chips (2/10/15 white, 5 min shown selected with the accent-tinted peach fill + orange border) render as a proper 2×2 capsule grid. "5 min" correctly preselected (matches `.standard`). "Start" (filled teal `PrimaryButton`) is fully visible and reachable at the bottom without scrolling on SE. No mascot present on this screen, consistent with rule 6.

**No visual defects found on any of the 6 screenshots.** No punitive colour/glyph/copy anywhere, mascot appears ONLY on the timing screen, all three screens fit SE without scrolling in the real simulator (matching the structural test results above), Dynamic Type wasn't separately captured on-device (see the honest limitation above — the structural test already establishes it wouldn't visibly differ anyway, since the fonts don't scale).

## Honest limitations

- Did not capture on-device Dynamic Type XXL screenshots (relied on the structural `sizeThatFits` test only) — given the finding above that `Typo`'s fixed-size fonts don't actually grow under `.dynamicTypeSize`, an on-device XXL screenshot would be visually indistinguishable from the default screenshots already captured, so this wasn't pursued as additional visual evidence.
- Did not test actual iOS notification permission prompts on-device (out of scope for a `-cravingPhase` preview entry point, which bypasses the real app resolution path entirely — notification behavior is covered structurally by both my and B's flow-level tests using `NoopNotificationScheduler`/spy schedulers).
- Did not re-verify Agents A's/B's file ownership boundaries beyond what `git status --short` on this worktree shows for MY OWN diff; trusted the orchestrator's statement that A and B are complete and integrated.

## Deviations from contract found

None in Agent A's UI or Agent B's domain/state code against the seven load-bearing rules or the integration gate — the only finding is the `endedAt`-on-natural-completion gap above, which is a gap relative to a doc comment's stated intent, not a violation of any numbered rule or acceptance criterion.
