# Phase 2 Onboarding — Validation Report (Agent C)

**Scope:** tests + real-device visual validation of the integrated Phase 2 onboarding flow (Agent A's UI on Agent B's domain/state/persistence). No production code was written or edited.

---

## 1. Tests added

| File | Tests | Covers |
|---|---|---|
| `PuffleyTests/Onboarding/Flow/OnboardingFlowNavigationTests.swift` | 7 | Back-nav preserves typed baseline/pace across a full round trip; CTA gating on boundary strings (`""`, `"0"`, `"501"`, `"abc"`, `"6.5"`, `"-3"` blocked; `"1"`, `"500"`, `"  60  "` pass); all three `TaperPace` presets drive a monotonically-ordered live preview; `OnboardingStep.allCases.count == 5`; `.completion` is terminal even after a fully-driven (not just `.preview`-seeded) flow |
| `PuffleyTests/Onboarding/Flow/OnboardingRelaunchPersistenceTests.swift` | 5 | **Real relaunch**: two independent `ModelContainer`s opened against the *same on-disk SQLite file* (not the same store instance, not `isStoredInMemoryOnly`) — plan and completion flag survive; a fresh `SwiftDataOnboardingStore` over the same container instance sees the same data; fresh-install reports not-complete/no-plan; abandoning onboarding partway (baseline typed, pace picked, no `complete()` call) persists nothing and a new `OnboardingState` restarts at `.welcome`; `complete()` makes the store report complete for `RootRouter` |
| `PuffleyTests/Onboarding/Validation/OnboardingOverflowVerificationTests.swift` | 3 | Every screen (including Baseline's above-maximum inline-error state and expanded estimate-helper state, and `OnboardingFlowView` on every step) fits its proposed width at 320pt and 440pt, using the `UIHostingController.sizeThatFits(in:)` technique from `GalleryOverflowVerificationTests.swift` |
| `PuffleyTests/Onboarding/Validation/OnboardingDynamicTypeTests.swift` | 7 | Same technique at `.xxxLarge` Dynamic Type, 320pt width, one test per screen/state |

**Total new tests: 22.** Deliberately *not* duplicated: the five-step advance order, the `.welcome`/`.completion` `canGoBack` boundary, the raw `BaselineRules` boundary table, per-pace rate/`standard`, `fourWeekPreview` fixtures, and same-instance store round-tripping — all already covered by Agent B's `PuffleyTests/Onboarding/Domain/**` (46 tests).

## 2. Test result

Ran against `iPhone 17 Pro, OS 26.2` (simulator `06148137-2B68-4099-BFD7-33800AFC9000`):

```
Test Suite 'All tests' passed at 2026-07-20 21:11:40.574.
	 Executed 96 tests, with 0 failures (0 unexpected) in 0.259 (0.300) seconds
** TEST SUCCEEDED **
```

96 = 74 pre-existing + 22 new. All pre-existing tests still pass unmodified.

## 3. Real simulator visual validation

Built and installed fresh (`simctl uninstall` → `install` → `launch`) per the mandatory-real-app protocol; no offscreen `drawHierarchy` snapshots were used.

**Screenshot captured and inspected: `/tmp/p2c-01-welcome.png` (Welcome screen, cold launch).**

What I saw:
- Mascot (`neutral`) renders correctly: the source sheet's dark background/blue glow have been removed, and the near-white cloud reads clearly against `#FAF8F5` canvas thanks to its dark outline — no contrast problem.
- No horizontal clipping at either edge — matches the passing overflow test for this screen.
- Dynamic Island clearance is clean; status bar sits above the mascot with no overlap.
- "Get started" CTA is bottom-anchored with visible clearance above the home indicator; no crowding.
- Spacing between mascot, headline, body copy, and CTA reads as generous/calm per the Headspace-derived brief, not cramped.
- No progress bar shown on Welcome — correct per contract (welcome/completion show none).

### Screens I could NOT reach or inspect

**Privacy, Baseline (all states), Pace, Completion, and the post-onboarding placeholder were not visually inspected.** I have no way to advance past Welcome in the running app:

- `xcrun simctl` has no tap/touch primitive (`simctl ui` only toggles appearance, not input).
- Driving taps via macOS UI scripting (`osascript`/System Events) requires Accessibility permission for the automating process; the call hangs indefinitely waiting on a permission dialog with no one present to approve it (verified — the `osascript` invocation was killed after a 6s timeout with no response).
- No `idb`/`idb_companion`/`applesimutils` is installed as an alternative automation path.
- Adding an XCUITest target or a debug launch-argument hook to jump to a step would require editing `Puffley.xcodeproj` or production code, both of which are outside my ownership for this task.

I am reporting this rather than implying full visual coverage. The four unreached screens *are* covered by the overflow and Dynamic Type tests above (structural width-fit only, not a human look at rendering, contrast, or the mascot's `settled` state on Completion or its absence on Pace).

## 4. Deviations from the frozen contract / ui-spec

None found in the code I read against `docs/phase-2-api-contract.md` and `docs/ui-spec.md` §8.1–8.3:
- Privacy's verbatim sentence matches exactly.
- Progress bar shows only on Privacy (1/3), Baseline (2/3), Pace (3/3); none on Welcome/Completion.
- Mascot states match the table: `neutral` on Welcome/Privacy/Baseline, `settled` on Completion, none on Pace.
- `TaperPace` rates (0.05/0.10/0.15) are sourced from the enum everywhere I checked; `grep -rn "0.05\|0.10\|0.15" Puffley/Features/Onboarding/Views` → zero hits (re-verified).
- `import SwiftData` is confined to `Puffley/Features/Onboarding/Persistence/`.

One **observation, not a defect**: `BaselineStepView` renders its inline validation message (`"Enter at least 1."` / `"...500 or fewer."`) in `Palette.outcomeOver`. The palette has no dedicated form-error token — `destructive` is reserved for irreversible actions and red is banned outside it — so this is a defensible reuse of the closest existing "noted, not alarming" token rather than a spec violation.

## 5. What I could not verify

- Visual appearance of Privacy, Baseline (valid/invalid/estimate-helper), Pace, and Completion in the running app (see §3) — only their structural width-fit, via tests.
- The post-onboarding placeholder and relaunch-after-completion behavior on-device (covered at the code/store level by `OnboardingRelaunchPersistenceTests`, not visually).
- Keyboard-visible behavior on Baseline's number pad in the real simulator (the scaffold's keyboard-safety mechanism is documented but I could not drive focus into the field without tapping).

No defects were found in the reachable code paths I could exercise; the coverage gap above is a tooling limitation of this environment, not a finding about the app.

---

## 6. Follow-up: vertical-overflow regression (defect found by the team lead, closed here)

The team lead found, via real simulator screenshots on a manually-created iPhone SE device, that `PrivacyStepView`'s "Continue" CTA rendered ~95% off-screen on SE (375×667pt) — reachable only by scrolling. My §1 overflow suite missed it entirely because every case in `OnboardingOverflowVerificationTests` proposes `.greatestFiniteMagnitude` for height and only reads back WIDTH — structurally incapable of seeing vertical overflow. This section documents closing that gap.

### 6a. What was added

`PuffleyTests/Onboarding/Validation/OnboardingVerticalFitTests.swift` — 4 test methods:
- `testEveryOnboardingScreenDoesNotRequireScrollingOnSE` / `...OniPhone17Pro` — every screen, both device content boxes (SE ≈375×647, 17 Pro ≈402×781, safe-area boxes not raw screen size)
- `testPrivacyCTADoesNotRequireScrollingOnSE` — the literal reported defect, isolated
- `testEveryOnboardingScreenDoesNotRequireScrollingOnSEAtXXLDynamicType` — smallest device × largest type, the worst case

**First attempt did not work, and I am reporting that rather than hiding it.** My first draft proposed a bounded height to `UIHostingController.sizeThatFits(in:)` — the same technique as the width check, pointed at the other axis. I ran it against the pre-fix code specifically to check it would fail, per your instruction, and it **passed** — a false negative, the exact failure mode you warned about. Root cause: `OnboardingScaffold`'s scrolling child is a `ScrollView`, and a vertical `ScrollView`'s entire purpose is to absorb taller-than-proposed content by scrolling rather than by reporting a taller ideal size. The width check works because there's no horizontal scrolling to absorb a width overflow; the same trick doesn't transfer to height, which IS the scroll axis.

The working version instead hosts each screen in a real, laid-out `UIWindow` at the target device size, forces layout, locates the backing `UIScrollView` in the hierarchy, and compares `contentSize.height` to `bounds.height` directly — `contentSize.height > bounds.height` is UIKit's own definition of "needs to scroll," which is exactly the condition that put the CTA off-screen.

**Limitation stated plainly (per your instruction, not glossed over):** these tests do not locate the `PrimaryButton` itself and read its on-screen frame — SwiftUI exposes buttons through an opaque `UIAccessibilityContainer` protocol, not as individually-findable `UIView`s in a `subviews` walk, and I didn't want a regression test depending on that undocumented shape. What's asserted instead is the necessary-and-sufficient condition for the CTA (the last item in the content column) to be on-screen without scrolling: `contentSize.height <= bounds.height`. This is a faithful proxy, not a weaker stand-in that only looks like one.

### 6b. Confirmed FAIL against the broken layout

Ran `-only-testing:PuffleyTests/OnboardingVerticalFitTests` against the pre-fix code on your `Puffley-SE` simulator (`B560A561-4BC5-487A-BF9F-92FF4BDCB921`):

```
Test Case '...testEveryOnboardingScreenDoesNotRequireScrollingOnSE]' : XCTAssertLessThanOrEqual failed: ("653.0") is greater than ("560.0") - Privacy on iPhone SE (375x647pt content box): content requires scrolling (contentSize.height=653.0pt > visible bounds.height=559.0pt) — the bottom-anchored CTA is below the fold
Test Case '...testPrivacyCTADoesNotRequireScrollingOnSE]' : XCTAssertLessThanOrEqual failed: ("653.0") is greater than ("560.0") - Privacy CTA reachability on iPhone SE ...
** TEST FAILED **
```

All 4 new test methods failed on the pre-fix code (13 individual `XCTAssert` failures across them). Beyond Privacy, the same run also caught **Baseline (all three states) and Pace failing on SE**, and **Baseline with the estimate helper expanded failing even on 17 Pro** (835.5pt content vs a 693pt box) — the defect is broader than the one screen you spotted; it's the shared scaffold mechanism, so it shows up on any screen whose content column is tall enough.

### 6c. Post-fix status: NOT YET CONFIRMED — Agent A's fix was still in progress

At the time of this commit, Agent A's fix exists only as an uncommitted work-in-progress in `puffley-onboarding-ui` (touching `OnboardingScaffold.swift` and all five screen views). I temporarily copied my test file (only — no production code) into that worktree to dry-run against A's in-progress diff, then deleted it immediately afterward; nothing was committed there and my own worktree's `Puffley/**` was never touched (I confirmed via `git status` in both worktrees before and after). Against that WIP snapshot, **the tests still failed** — Privacy, Baseline (all states), and Pace still required scrolling on SE, with a similarly-sized overflow (533pt content vs a 464pt box). This is very likely because A's fix was mid-edit, not a finished state, so I'm not reporting this as "the fix doesn't work" — only that I have not yet been able to confirm a passing post-fix state, because a finished, committed fix does not yet exist in a branch I can point my tests at.

**Requesting:** ping me (or merge into `phase2/onboarding-tests`) once Agent A's fix is committed, and I'll re-run `OnboardingVerticalFitTests` plus the full suite immediately and report the pass/fail result before you re-merge.

### 6d. Exact test result (pre-fix, my own worktree, full suite)

```
Test Suite 'PuffleyTests.xctest' failed at 2026-07-20 21:30:14.872.
	 Executed 100 tests, with 13 failures (0 unexpected) in 0.434 (0.466) seconds
```

All 13 failures are within the 4 new `OnboardingVerticalFitTests` methods (confirmed by grep over the run log — no other suite regressed). 100 = 96 previously-reported + 4 new methods. This FAIL is expected and correct at this point in the workflow — the fix has not landed yet.

---

## 7. Follow-up #2: `OnboardingVerticalFitTests` became a false positive on the FIXED code — replaced with `OnboardingCTAVisibilityTests`

Agent A's fix merged (commit `8789c56`/`b9ac078`). Per the team lead's report, the fix moves the CTA out of the scrollable content entirely — `OnboardingScaffold` now reads an `.onboardingCTA(...)` preference and renders the button as a **sibling below** the `ScrollView`, pinned to the viewport, rather than as the last item inside scrollable content sized to fill the screen.

This broke §6's assertion, and correctly so — I want to be precise about *why*, because it's not a minor tweak, it's the assertion testing the wrong thing:

`scrollView.contentSize.height <= bounds.height` ("content never needs to scroll") was a valid proxy for "CTA reachable" only while the CTA lived *inside* the thing that scrolls. Once the CTA is a sibling, the content column above it is *allowed* — correctly, intentionally — to be taller than its `ScrollView`'s allocated frame and scroll; that no longer says anything about the CTA, which is now always laid out in its own fixed slot regardless of how tall the content above it is. Running the full suite after fast-forwarding my worktree onto `main` (which now includes the fix) showed exactly this: `OnboardingVerticalFitTests` failed on the *fixed* code with 12 failures. I did not patch the assertion; I replaced the file, per the team lead's explicit instruction not to reinstate the stale "never scrolls" invariant.

### 7a. What replaced it

`PuffleyTests/Onboarding/Validation/OnboardingCTAVisibilityTests.swift` (`OnboardingVerticalFitTests.swift` deleted, not kept alongside). 7 test methods — `testEveryOnboardingScreenCTAHasAVisibleSlotOnSE` / `...OniPhone17Pro`, `testPrivacyCTAHasAVisibleSlotOnSE`, `testPaceCTAHasAVisibleSlotOnSE`, `testBaselineWithEstimateHelperExpandedCTAHasAVisibleSlotOnSE` / `...OniPhone17Pro` (the case that overflowed even on 17 Pro pre-fix and that the team lead couldn't verify visually), `testEveryOnboardingScreenCTAHasAVisibleSlotOnSEAtXXLDynamicType`.

**I did attempt to locate the `PrimaryButton`'s actual on-screen frame first**, per the team lead's instruction to try that before falling back. I hosted `PrivacyStepView` in a real, laid-out `UIWindow` and dumped the entire `UIView` hierarchy recursively (class name, frame, accessibility label, at every depth). Result: `_UIHostingView` has exactly **one** meaningful descendant — `PlatformContainer` → `HostingScrollView` (the `ScrollView`'s backing `UIScrollView`) → its content and a scroll indicator. The mascot, text, speech bubble, option rows, and — critically — the pinned CTA row are not materialized as individual `UIView`s at all; SwiftUI draws them directly. There is no button `UIView` and no populated `accessibilityElements` array to read a frame from. This confirmed the team lead's own anticipated limitation rather than being a shortcut I took without checking.

**What I assert instead:** `OnboardingScaffold`'s `VStack(spacing: 0) { header; ScrollView { ... }; cta }` gives the header and CTA row their full natural height first (neither is flexible) and hands the `ScrollView` whatever's left — so `window.height - scrollView.frame.maxY` (in **window coordinates**, see next paragraph) is exactly the height allocated to the CTA row. Asserting that's ≥ 44pt (`docs/ui-spec.md` §3's own minimum tap target) is a non-hardcoded, faithful proxy for "the CTA has a real, on-screen slot" — not a re-assertion that content never scrolls.

**A real bug I found and fixed while building this, worth recording:** my first pass compared `scrollView.frame.maxY` directly against the window height and got nonsensical results — pre-fix, Privacy/Baseline/Pace read as *passing* (88pt "slot") while Welcome/Completion read as failing (28pt), which is backwards from the known defect. Cause: `UIView.frame` is relative to its *immediate superview*, not the window — I was comparing a locally-relative coordinate against a window-absolute one. Fixed with `scrollView.convert(scrollView.bounds, to: nil)` to map into window coordinates before comparing. After the fix, pre-fix code correctly shows **0.0pt** CTA slot on every single screen (verified below), not the noisy mixed result from the coordinate bug. I'm recording this because it's exactly the kind of measurement bug that produces a test which looks like it's testing the right thing while actually testing coordinate-space noise — caught here only because I insisted on seeing the pre/post numbers rather than trusting a green run.

### 7b. Confirmed FAIL against pre-fix, PASS against post-fix — both directions checked

Per the team lead's note, checked out the pre-fix files at commit `c150d74` directly into this worktree (`git checkout c150d74 -- <6 files>`), ran the new suite, then restored with `git checkout HEAD -- <same 6 files>` immediately after. `git status --short -- Puffley/` was empty before the checkout and empty again after the restore — confirmed clean both times, nothing left modified in `Puffley/**`.

**Pre-fix (`c150d74`), all 7 methods, every screen, both devices — uniform 0.0pt slot:**
```
DEBUG Welcome on iPhone SE: scrollView.frameInWindow=(0.0, 28.0, 375.0, 619.0) ctaSlotHeight=0.0
DEBUG Privacy on iPhone SE: scrollView.frameInWindow=(0.0, 88.0, 375.0, 559.0) ctaSlotHeight=0.0
DEBUG Baseline (valid) on iPhone SE: scrollView.frameInWindow=(0.0, 88.0, 375.0, 559.0) ctaSlotHeight=0.0
DEBUG Baseline (estimate helper expanded) on iPhone 17 Pro: scrollView.frameInWindow=(0.0, 88.0, 402.0, 693.0) ctaSlotHeight=0.0
DEBUG Completion on iPhone SE: scrollView.frameInWindow=(0.0, 28.0, 375.0, 619.0) ctaSlotHeight=0.0
Test Suite 'OnboardingCTAVisibilityTests' failed ...
** TEST FAILED **
```
All 7 methods failed (debug print was temporary, removed before the final commit).

**Post-fix (restored `HEAD`), same 7 methods:**
```
Test Case '...testEveryOnboardingScreenCTAHasAVisibleSlotOnSE]' passed (0.039 seconds).
Test Case '...testEveryOnboardingScreenCTAHasAVisibleSlotOniPhone17Pro]' passed (0.075 seconds).
Test Case '...testPrivacyCTAHasAVisibleSlotOnSE]' passed (0.005 seconds).
Test Case '...testPaceCTAHasAVisibleSlotOnSE]' passed (0.006 seconds).
Test Case '...testBaselineWithEstimateHelperExpandedCTAHasAVisibleSlotOnSE]' passed (0.014 seconds).
Test Case '...testBaselineWithEstimateHelperExpandedCTAHasAVisibleSlotOniPhone17Pro]' passed (0.117 seconds).
Test Case '...testEveryOnboardingScreenCTAHasAVisibleSlotOnSEAtXXLDynamicType]' passed (0.039 seconds).
Test Suite 'OnboardingCTAVisibilityTests' passed ...
** TEST SUCCEEDED **
```
All 7 pass. Both directions of the discipline you asked for are satisfied: fails pre-fix, passes post-fix, on the actual committed fix (not a WIP snapshot this time).

### 7c. Full suite, post-fix

```
Test Suite 'All tests' passed at 2026-07-20 21:50:27.717.
	 Executed 103 tests, with 0 failures (0 unexpected) in 0.453 (0.480) seconds
** TEST SUCCEEDED **
```
103 = 96 (pre-§6 baseline) − 4 (`OnboardingVerticalFitTests`, deleted) + 7 (`OnboardingCTAVisibilityTests`, its replacement). Ran on `Puffley-SE` (`B560A561-...`); also spot-checked `OnboardingCTAVisibilityTests` alone on the 17 Pro simulator with the same result.

### 7d. Limitation, restated

Same as before, now more specific: this does not prove the button is tappable at an exact pixel position, because SwiftUI gives this test no `UIView` or accessibility-container entry to read one from (verified by direct hierarchy dump, not assumed). It proves the CTA's row has a real, non-collapsed, ≥44pt-tall slot pinned within the visible window — which is what `OnboardingScaffold`'s actual layout mechanism guarantees translates to full visibility, and which is definitively absent (0.0pt, on every screen) in the code that shipped the reported defect.
