# Phase 1 Validation Checklist

Owned by Agent C. Lives inside `PuffleyTests/` (not `docs/`) per the ownership
boundaries in `docs/phase-1-api-contract.md` §C2.

This is an honest accounting of what Phase 1 verifies automatically, what the
`ComponentGallery` makes visually inspectable, and what remains genuinely
unverified after this agent's work. Do not treat a green test run as proof
Phase 1 is visually correct — read the gaps section.

---

## 1. Automatically verified by `PuffleyTests`

| Area | Test file | What it proves |
|---|---|---|
| Component initializer signatures | `APIContractConformanceTests.swift` | Every documented initializer in `docs/phase-1-api-contract.md` §A4–A6, §B2, §C1 compiles, including default-argument shorthand (e.g. `PrimaryButton("x") {}`). A signature drift is a **build failure**, not a test failure — the strongest guarantee this suite offers. |
| `LogButtonKind` cases | `APIContractConformanceTests.swift` | Both `.increment` and `.batch` exist. |
| `Palette` token count | `TokenCompletenessTests.swift` | Exactly 18 tokens, matching §A1. |
| `Typo` style count | `TokenCompletenessTests.swift` | Exactly 11 styles, matching §A2. |
| `Space` numeric values | `TokenCompletenessTests.swift` | s1–s9 equal 4/8/12/16/20/24/32/40/56 exactly, matching ui-spec §3. |
| `Radius` numeric values | `TokenCompletenessTests.swift` | xs/sm/md/lg/xl/full equal 8/12/16/20/28/999 exactly, matching ui-spec §4. |
| `PuffleyMascotState.allCases` | `MascotTests.swift` | Exactly 4 cases: neutral, attentive, settled, resting. |
| Mascot rawValue casing | `MascotTests.swift` | All rawValues are lowercase. |
| Mascot asset resolution | `MascotTests.swift` | For each state, `"Mascot" + rawValue.capitalized` resolves via `UIImage(named:)` against the running app bundle (test target is hosted — `TEST_HOST` set in `project.pbxproj`). Catches a missing or misnamed `.imageset`. |
| Mascot hosting smoke test | `MascotTests.swift` | All four states can be wrapped in `UIHostingController` and laid out without crashing. |
| No punitive red | `NoPunitiveRedTests.swift` | `outcomeGood` and `outcomeOver` RGB are compared (Manhattan distance) against iOS `systemRed` ≈ `(1.0, 0.23, 0.19)` and must differ by more than 0.3. Both pass comfortably (`outcomeGood` = teal `#17726A`, `outcomeOver` = clay-grey `#A8907C`). |

Run: `xcodebuild test -project Puffley.xcodeproj -scheme Puffley -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.2'`

---

## 2. Verified visually via `ComponentGallery`

The gallery (`Puffley/DesignSystem/ComponentGallery.swift`) renders every
component, in every meaningful state, using the real integrated types — no
stubs. Open it in an iOS Simulator or via `#Preview` and manually confirm:

- **Colour** — all 18 swatches render distinct, legible colours on `canvas`; none of the outcome tokens read as alarm-red at a glance.
- **Typography** — all 11 styles are visually distinct in size/weight; Rounded vs Text design is visible (headings/numerals vs body).
- **Spacing / radius** — the step scale increases monotonically and the radius scale is visibly stepped.
- **Buttons** — six styles × enabled/disabled: disabled states show reduced opacity (38%) but remain legible; no button shows the rejected "ledge" shadow; `LogButton` pair is visibly the tallest/most prominent control.
- **Cards** — `BaseCard` shows border + shadow together; `StatTile` label→value→context hierarchy reads correctly with and without a delta pill; `OptionRow` selected state shows `primaryTint` fill + `primaryBright` 2pt border + checkmark, clearly distinct from unselected; `SpeechBubble` tail points down toward where a mascot would sit.
- **EstimateBadge** — `isEstimate: true` renders the hollow `~ estimated` pill; `isEstimate: false` renders **nothing** (confirm no residual padding/frame artifact).
- **OnboardingProgressBar** — fill width increases 1/3 → 2/3 → 3/3 correctly.
- **Mascot** — all four states are legible and distinguishable from each other at both 120pt and 72pt; the near-white cloud has enough contrast against `canvas` (`#FAF8F5`) to read without relying on VoiceOver; no visible dark background or blue glow bleeding through (ui-spec §7's "two known asset issues").

---

## 3. NOT verified — genuine gaps

Be honest about these; they are not covered by this suite or the gallery and
require separate, deliberate verification:

1. **On-device / real-hardware contrast.** The 4.5:1 (3:1 for ≥24pt) contrast requirement in ui-spec §1 is **not** measured by any test here — there is no automated contrast checker in this suite. `inkTertiary` on `canvas`/`surface` and `outcomeOver` on `canvas`/`surface` are flagged in the spec itself as the likeliest to fail and need an Accessibility Inspector contrast check or a manual calculation, not just a "doesn't look red" test.
2. **Dynamic Type at accessibility sizes.** `ComponentGallery.swift` includes a `#Preview` pinned to `.accessibilityExtraExtraExtraLarge`, but no automated test asserts layouts don't clip or truncate at XXL and above. Must be checked by hand in the gallery preview and ideally on-device.
3. **`.accessibilityHidden(true)` on `PuffleyMascot`.** `MascotTests.swift` only proves the component hosts without crashing — XCTest (no ViewInspector, no UI test target in this project) cannot reliably assert that a SwiftUI `.accessibilityHidden(true)` modifier actually removes an element from the accessibility tree; a UIKit accessibility-container walk was considered and rejected as fragile/flaky across simulator/SwiftUI versions rather than a genuine signal. **Must be checked manually** with Xcode's Accessibility Inspector or VoiceOver: confirm the mascot is never announced and never receives focus.
4. **Cross-fade timing (~300ms) and absence of any other mascot animation.** Not testable via XCTest without recording/inspecting animation curves. Verify visually by toggling state in a debug harness or the gallery and eyeballing the transition.
5. **VoiceOver labels/values for interactive components** (`OptionRow` selection announcement, `OnboardingProgressBar`'s `accessibilityLabel`/`accessibilityValue`) are implemented in source but not exercised by any test. Verify manually with VoiceOver.
6. **Colour-blind safety of the estimate treatment** (hollow marker distinct from filled, independent of colour) — visually plausible in the gallery's `EstimateBadge` section, but not verified against an actual colour-blindness simulator.
7. **Real device rendering of the mascot assets** — the gallery relies on the simulator; the known dark-background/blue-glow asset issues named in ui-spec §7 were reported as resolved by Agent B, but this agent did not pixel-inspect the PNGs themselves, only confirmed the four imagesets exist and resolve.

---

## 4. Contract / spec disagreements found during validation

Agent A's button implementations self-document two intentional deviations
from a literal reading of the spec, both flagged in source comments for
orchestrator review rather than silently resolved:

- **`LogButton` corner radius.** `docs/ui-spec.md` §5's button preamble says "All buttons ... `radiusMD`" with no exception carved out, while §4's radius table explicitly lists "hero log buttons" under `radiusLG` (20). Implemented using `Radius.lg`, following the more specific §4 table row. This is a self-contradiction in the spec itself, not an implementation bug — see `Puffley/DesignSystem/Buttons/LogButton.swift`.
- **`CravingButton` label colour.** ui-spec §5 specifies the literal hex `#8A4A1F` for this button's label, but that colour has no `Palette` token (the frozen contract's §A1 token list does not include it), and `Palette` is frozen. Implemented as a private, file-scoped constant in `CravingButton.swift` (mirroring `EstimateBadge`'s "single render site" pattern) rather than being added to `Palette` unilaterally or silently swapped for an existing token.

Both are pre-existing, already flagged by Agent A in source comments; this
agent did not modify either file (out of scope — `Buttons/*.swift` is owned
by Agent A) and is surfacing them here for orchestrator visibility, per this
agent's brief to report contract disagreements honestly rather than paper
over them.

No other disagreements between the integrated `Palette` / `Typo` / `Space` /
`Radius` / button / card / badge / progress-bar / mascot implementations and
`docs/phase-1-api-contract.md` were found — all signatures, token names, and
numeric values match exactly.
