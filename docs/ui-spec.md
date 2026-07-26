# Puffley — UI Specification

**Status:** Draft for approval. No implementation.
**Companion to:** `.omc/specs/deep-interview-puffley-mvp.md`, `.omc/plans/puffley-mvp-consensus-plan.md`
**Scope:** iOS 17+, SwiftUI, iPhone, portrait. Light appearance only for MVP (see §9).

---

## 0. What was taken from the references, and what was not

| Reference | Taken | Deliberately rejected |
|---|---|---|
| Duolingo onboarding (×4) | Mascot + speech-bubble pairing; one question per screen; full-width bottom-anchored CTA; selectable option rows with tinted selected state; thin top progress bar | Saturated primary green; the 4pt "3D ledge" under buttons; ALL-CAPS button labels; celebration animations; mascot reacting to performance |
| Headspace Today | Warm off-white canvas; generous card padding; soft card elevation; calm sectioning; bottom tab bar | Illustrated photographic thumbnails; social proof ("457 meditating") |
| beehiiv dashboard | Stat-tile grouping; delta pill next to a headline number | **The streak card** — violates the "no streaks" constraint and the "no fake celebration" brief. Not imported in any form. |
| Mixpanel dashboard | Line-chart conventions: thin strokes, muted gridlines, dotted line for projected/uncertain data | Desktop density; multi-series legends; anything requiring a data table |

**Direction in one line:** Headspace's calm surface and restraint, wearing Duolingo's onboarding structure, with none of Duolingo's toy or gamified cues.

---

## 1. Colour palette

Semantic tokens. Feature code references the semantic name, never the hex.

### Canvas & surface
| Token | Hex | Use |
|---|---|---|
| `canvas` | `#FAF8F5` | App background. Warm off-white — the single biggest "premium, not clinical" lever. Never pure white. |
| `surface` | `#FFFFFF` | Cards, sheets, input fields |
| `surfaceSunken` | `#F2EFEA` | Inset wells, chart plot background, disabled fills |
| `hairline` | `#E7E2DA` | 1px card borders and dividers |

### Ink
| Token | Hex | Use |
|---|---|---|
| `inkPrimary` | `#1C1B19` | Headings, hero numerals, body |
| `inkSecondary` | `#5C574F` | Supporting copy, labels |
| `inkTertiary` | `#8E877C` | Captions, axis labels, placeholders |
| `inkOnColor` | `#FFFFFF` | Labels on filled primary |

### Brand
| Token | Hex | Use |
|---|---|---|
| `primary` | `#17726A` | Primary buttons, active states, text on light |
| `primaryBright` | `#2AA79A` | Chart actual-use line, large fills, selected borders |
| `primaryTint` | `#E6F2F0` | Selected row background, subtle badges |
| `primaryPressed` | `#125B55` | Pressed state |

Deep desaturated teal: reads calm and health-adjacent without the clinical navy or the Duolingo-green energy.

### Accent
| Token | Hex | Use |
|---|---|---|
| `accent` | `#E9925E` | Mascot warmth, craving/delay channel, sparing highlight |
| `accentTint` | `#FDF0E6` | Delay-timer background wash |
| `accentInk` | `#8A4A1F` | Label colour on `accentTint` surfaces (craving channel) |

### Semantic outcome — **no red anywhere in an outcome path**
| Token | Hex | Use |
|---|---|---|
| `outcomeGood` | `#17726A` | Under target. Same as primary — success is quiet, not a different loud colour. |
| `outcomeOver` | `#A8907C` | Over target. Warm clay-grey: legible, unmistakably *not* alarm. |
| `outcomeNeutral` | `#8E877C` | No data / not logged |
| `destructive` | `#B4503C` | **Only** for irreversible data actions (delete all data). Never for consumption outcomes. |

`#FF3B30`-family red is banned outside `destructive`. Enforce by grep in review.

### Data-honesty treatment
Estimated entries must be distinguishable **without relying on colour** (binding constraint; also colour-blind safety):
- Chart: **hollow** point markers, 1.5pt `primaryBright` stroke, no fill (exact logs are filled).
- Numerals: `~` prefix — `~14`, `about 18% fewer`.
- `EstimateBadge` is the single render site for both treatments.

**Verify before build:** all text pairings against `canvas` and `surface` must clear 4.5:1 (3:1 for ≥24pt). `inkTertiary` and `outcomeOver` are the two to check first — they are the likeliest to fail.

---

## 2. Typography hierarchy

**SF Pro Rounded** for display, numerals, buttons. **SF Pro Text** for body and long copy. Both system faces: no licensing, no bundle weight, full Dynamic Type support out of the box. Rounded delivers "youthful" without a novelty face delivering "childish".

| Style | Face / Weight | Size / Line | Dynamic Type | Use |
|---|---|---|---|---|
| `heroNumeral` | Rounded Bold | 64 / 68 | `.largeTitle` (constrained) | Today's count. The one number that dominates. |
| `display` | Rounded Bold | 34 / 40 | `.largeTitle` | Screen hero titles |
| `title1` | Rounded Semibold | 28 / 34 | `.title` | Section heads |
| `title2` | Rounded Semibold | 22 / 28 | `.title2` | Card titles |
| `headline` | Text Semibold | 17 / 22 | `.headline` | Row titles, emphasis |
| `body` | Text Regular | 17 / 24 | `.body` | Primary copy, speech bubbles |
| `callout` | Text Regular | 16 / 21 | `.callout` | Secondary copy |
| `subhead` | Text Medium | 15 / 20 | `.subheadline` | Labels above values |
| `footnote` | Text Regular | 13 / 18 | `.footnote` | Captions, chart axes |
| `caption` | Rounded Medium | 12 / 16 | `.caption` | Badges, pills |
| `buttonLabel` | Rounded Semibold | 17 / 22 | `.headline` | All buttons. **Sentence case, never ALL CAPS.** |

Rules: max **three** type sizes per screen. Numerals use `.monospacedDigit()` everywhere a value updates live, so counts don't jitter. Support Dynamic Type to XXL without truncation; above XXL, stacked layouts may reflow but must not clip.

**Implementation (Dynamic Type).** Every `Typo` style is a text-style-anchored system font (`Font.system(_:design:weight:)`) — the anchors in the table above — so the styles scale with the user's content-size setting to accessibility sizes. The anchor sizes were chosen so the default-size point values match the "Size / Line" column exactly, preserving the hierarchy at the default size. The `heroNumeral` is the one exception: no text style is 64pt, so it is applied via the `heroNumeralFont()` modifier — a `@ScaledMetric` scaling of a 64pt base relative to `.largeTitle`, **constrained** to a documented cap (96pt) with `minimumScaleFactor` so a single dominant number grows for low-vision users without ever forcing horizontal overflow on small devices. Fixed-size (`Font.system(size:)`) product usage is prohibited; the only fixed-size specimens live in the component gallery (`Typo.Specimen`).

---

## 3. Spacing system

4pt base grid. Named steps only — no arbitrary values.

| Token | pt | Use |
|---|---|---|
| `space1` | 4 | Icon-to-label, badge padding |
| `space2` | 8 | Tight internal grouping |
| `space3` | 12 | Row internal padding |
| `space4` | 16 | Default card padding, control gaps |
| `space5` | 20 | **Screen horizontal margin**; generous card padding |
| `space6` | 24 | Between related cards |
| `space7` | 32 | Between sections |
| `space8` | 40 | Above bottom-anchored CTA |
| `space9` | 56 | Hero breathing room |

Fixed decisions: screen margin **20**, card gap **16**, section gap **32**, minimum tap target **44×44** (log buttons far exceed it), bottom CTA sits **24** above the safe-area inset.

---

## 4. Corner-radius system

| Token | pt | Applied to |
|---|---|---|
| `radiusXS` | 8 | Badges, pills, chart tooltips |
| `radiusSM` | 12 | Input fields, small chips |
| `radiusMD` | 16 | **Default card**, buttons, option rows |
| `radiusLG` | 20 | Chart card, hero log buttons, sheets |
| `radiusXL` | 28 | Modal sheet top corners |
| `radiusFull` | ∞ | Avatar, timer ring, capsule tags |

Rule: nested corners step down one token (a `radiusMD` chip inside a `radiusLG` card). Fully-capsule buttons are rejected — at 56pt height they read pill-shaped and toy-like.

---

## 5. Button styles

All buttons: height **56**, `radiusMD`, `buttonLabel`, spring press-scale to 0.97, haptic on commit. **Exception — hero log buttons:** height **72**, `radiusLG` (per §4). *(Resolved during Phase 1: this line previously said `radiusMD` for all buttons while §4's table listed hero log buttons under `radiusLG`. §4 wins — the larger button carries the larger radius. Implemented as `Radius.lg`.)*

| Style | Fill | Border | Label | Use |
|---|---|---|---|---|
| **Primary** | `primary` | none | `inkOnColor` | One per screen. Bottom-anchored, full width minus margins. |
| **Secondary** | `surface` | 1.5pt `hairline` | `primary` | Alternate action ("I'll set this later") |
| **Tertiary** | none | none | `primary` | Inline, low-emphasis; 44pt height |
| **Log — `+1`** | `primary` | none | `inkOnColor` | 72pt tall. The most important control in the app. |
| **Log — `+5`** | `primaryTint` | 1.5pt `primaryBright` | `primary` | Sits beside `+1`. Always writes `isEstimate = true`. |
| **Craving** | `accentTint` | 1.5pt `accent` | `accentInk` | Distinct channel from consumption logging |
| **Destructive** | `surface` | 1.5pt `destructive` | `destructive` | Delete-all-data only |

Explicitly rejected: Duolingo's darker "ledge" under the button face. It is the single strongest childish signal in the references. Use instead `shadow(y: 2, blur: 8, opacity: 0.06)`.

Pressed = `primaryPressed` fill + scale 0.97. Disabled = 38% opacity; the primary CTA should be disabled only when input is genuinely invalid.

**Speed budget:** `+1` must commit in one tap with no confirmation, no modal, no animation blocking the next tap. Haptic fires on commit, not on completion of any animation. Two rapid taps must register two puffs.

---

## 6. Card styles

| Card | Spec |
|---|---|
| **Base** | `surface`, `radiusMD`, padding `space5`, 1px `hairline` border, `shadow(y:2, blur:8, 0.05)`. Border + shadow both — the border does the work on warm canvas where shadow alone disappears. |
| **Stat tile** | Base, padding `space4`. `subhead` label → `title1` value → `footnote` context. Optional delta pill (`caption`, `radiusXS`, `primaryTint`). |
| **Chart card** | `radiusLG`, padding `space5`, plot area inset `space4`. Only card allowed to exceed 280pt tall. |
| **Option row** | `surface`, `radiusMD`, 1.5pt `hairline`, min-height 64, padding `space4`. **Selected:** `primaryTint` fill + 2pt `primaryBright` border + checkmark. (Duolingo's pattern, recoloured.) |
| **Speech bubble** | `surface`, `radiusMD`, 1.5pt `hairline`, padding `space4`, 10pt tail toward mascot. Max **2 lines / ~70 chars**. |
| **Timer card** | `accentTint`, `radiusLG`, padding `space6`, no border, no shadow. |
| **Empty state** | No border, no shadow, `inkTertiary` centred copy. Absence should feel like space, not a broken component. |

Cards never nest more than one level. Never stack a shadowed card on a shadowed card.

---

## 7. Mascot usage rules

**Character:** a small, soft, cloud-like creature. Rounded silhouette, no hard edges, no limbs that suggest bouncing or dancing. Calm by default. Scale: ~120pt tall in onboarding, ~72pt in check-ins and the timer. Never larger than the hero numeral it shares a screen with.

**Approved asset:** `design-references/mascot.png`, a 2×2 four-state sheet. Production task in the plan at §E-M.

| Sheet position | Asset name | Expression |
|---|---|---|
| top-left | `MascotNeutral` | open eyes, flat mouth — at rest |
| top-right | `MascotAttentive` | wide bright eyes, small open mouth — alert, turned toward the user |
| bottom-left | `MascotSettled` | closed eyes, small smile — contented |
| bottom-right | `MascotResting` | closed eyes, lower and wider silhouette — asleep |

Implementation: a single `PuffleyMascot` SwiftUI component backed by a `PuffleyMascotState` enum (`neutral`, `attentive`, `settled`, `resting`). The component is the only call site that names an asset, and it applies `.accessibilityHidden(true)` internally so no caller can forget it. State changes cross-fade over ~300ms; there is no other animation except the delay timer's breathing loop, which the timer view applies to `attentive`.

**Two known asset issues, handled in §E-M:** the source sheet has a dark background and a cool-blue glow beneath each state (both must be removed — the glow clashes with the warm canvas and teal palette), and `resting` is wider and lower than the others (all four must be scale- and baseline-normalised or the cross-fade will visibly jump). Contrast is also a live risk: a near-white cloud on `#FAF8F5` rests entirely on its dark outline, unverified on device.

Puffley carries the "supportive, not clinical" burden. It is also the fastest way to become childish or to fake celebration, so its reactions are tightly bounded.

### What it reacts to — and what it must not

The mascot is responsive, not inert. But its **expression** reacts to **trajectory and to the user's own actions**, never to **a single day's shortfall**. The distinction is the whole design. (The one exception is the Today load cloud, specified below — it reacts to the day's count by *mass*, not by expression.)

| Reacts to | Does not react to |
|---|---|
| The multi-day trend improving (a settled, contented state) | Today's count going over target |
| Completing a delay timer — either outcome | Which outcome the user reported |
| Finishing onboarding, finishing a check-in | The size of any single day's number |
| A craving being logged (attentive, present) | The user skipping days or disengaging |

**Reaction state set — exactly four, nothing else drawn:**
1. `neutral` — default. Soft, at rest.
2. `attentive` — craving logged, delay running. Slightly alert, turned toward the user.
3. `settled` — the 7-day trend is below the prior week. Contented, gently pleased. **Never triumphant.**
4. `resting` — check-in complete, day closed. Eyes soft/closed.

There is no sad state, no concerned state, no disappointed state in the expression set. If a designer draws one, it is out of spec.

### The Today load cloud

The Today screen carries its own asset set, `MascotLoad0`…`MascotLoad5`, drawn by `PuffleyLoadMascot` from a `PuffleyLoadStage`. **The four-expression rules above do not govern it** — it is a different object with a different job: showing the day's load. Stage boundaries are integer arithmetic against `count/target` — clear (0), light (<25%), gathering (<50%), heavy (<75%), laden (<100%), full (≥100%).

The cloud grows heavier, greyer and visibly wearier as the count approaches the day's limit. This is deliberate and is the one place the character reflects a single day's number.

Constraints that keep it non-punitive:
- **No red, no alarm, no banner.** The heaviest stage is grey and downcast — weather, not a verdict.
- **`full` is terminal.** 1 over the limit and 50 over draw identically. There is no "worse", so the screen can never escalate against the user.
- **It falls as well as rises.** The ramp is a function of the current count, so an undo or a new day lightens it immediately. Nothing is held against tomorrow.
- **Fixed frame, growing artwork.** All six assets share one canvas and one baseline; the frame never changes, so nothing below the cloud reflows and the stage change is a plain cross-fade.
- Still decorative, still `.accessibilityHidden(true)` — the hero numeral carries the fact in words.

**Rule 4 below ("never animates during logging") still holds in spirit:** the only thing that moves on a `+1` is the ~400ms cross-fade between stages, and only when a boundary is crossed. No bounce, no scale pulse, no reflow.

**Why `settled` keys off the 7-day trend, not the day:** it is the only reaction tied to performance, and a weekly window means a single hard day cannot take it away. That is the direct visual expression of "one difficult day should not erase progress."

### Where it appears
- Onboarding — every step (this is where it earns trust)
- Empty states — first launch, no data yet
- Delay timer — calm companion presence during a craving
- Reflection — greeting only, at the top, before the numbers

### Where it must never appear
- **Anywhere near a consumption number** — not on the Progress chart, not on the weekly change card. (Today's count is the one exception: it carries the load cloud, not an expression state. See "The Today load cloud" above.)
- **In the "gave in" outcome path.** A character present when the user reports failure reads as disappointment regardless of expression. This is the single most important rule here.
- On the over-target state.
- More than once per screen.

### Behavioural rules
1. **Never reacts to a single day's number.** State changes come from the 7-day trend or from user actions — never from today's count crossing target. See the reaction table above.
2. **Never disappointed, never sad, never concerned.** Four states only; nothing else is drawn.
3. **No confetti, no fireworks, no trophies, no level-ups.** `settled` is a posture, not an event. Encouragement is one calm line of copy, at most.
4. **Never animates during logging.** Today's screen must stay still and fast — the `+1` path has no mascot in it at all.
5. **Delay timer:** `attentive`, with a slow ambient breathing loop (~4s). No countdown urgency, no reaction at zero, and the same state regardless of which outcome the user then reports.
6. **Speech bubbles:** second person, lower-case-friendly, no exclamation stacking, max one `!` per screen and none at all in reflection or progress. Never says "you failed", "you slipped", "bad day", "streak", "don't give up".
7. Animation limited to: the timer breathing loop, and a soft cross-fade between states (~300ms). No idle animation anywhere — this is what keeps it off the dashboard in spirit as well as in placement.

Accessibility: mascot is decorative — `.accessibilityHidden(true)`. Any information it conveys must also exist in text.

---

## 8. Screen-by-screen layout

Common: `canvas` background, 20pt margins, back chevron top-left at 44×44, primary CTA bottom-anchored 24pt above safe area.

### 8.1 Onboarding — Privacy (1/3)
Thin progress bar (4pt, `radiusFull`, `primaryTint` track, `primaryBright` fill) under the nav. Mascot centred at ~35% height, speech bubble above it. `display` headline: "Your data stays on your phone." `body` supporting line naming no-account/no-cloud. Primary: "Get started". Tertiary below: "How this works".

### 8.2 Onboarding — Baseline (2/3)
Speech bubble: "Roughly how much do you vape now?" Large numeric field, `heroNumeral`, centred, `surfaceSunken` well, `radiusSM` — number pad, no stepper. Below: `callout` tertiary link "Help me estimate" → expands two fields (times/day × puffs/time) whose product fills the field. **Both inputs bounded**; the resulting baseline is clamped to 1–500 and the field shows the clamp rather than silently accepting. `footnote`: "A rough number is fine — you can change this later." Primary: "Continue" (disabled only while empty).

### 8.3 Onboarding — Pace (3/3)
Speech bubble: "How gradually do you want to go?" Three option rows (Gentle / Steady / Faster) — each `headline` name, `footnote` description. Below the selection, a **preview card**: "In 4 weeks, about **N a day**." Updates live on selection. This is the only forward-looking number the app ever shows. Primary: "Start".

### 8.4 Today *(the screen that must be fastest)*
Greeting `subhead` (`inkSecondary`), then the hero block: `heroNumeral` count, `title2` "of N today" beneath in `inkSecondary`. No ring, no gauge, no progress arc — a number and its target, nothing competing.

Below, side-by-side log buttons: `+1` (primary, 72pt) and `+5` (tinted, 72pt), `space4` gap. Under them, a `tertiary` row: "Add earlier today" → retroactive sheet.

Session control is a single `secondary` button below: "Start session" ↔ "End session · 12m". Not a card — sessions are optional (R-3) and must not visually outrank logging.

Bottom tab bar: Today · Progress · Settings.

**Over target:** the count colour shifts to `outcomeOver` and a single `footnote` line appears: "Above today's number." No banner, no icon, no mascot, no colour change to the background.

### 8.5 Reflection
Mascot + bubble at top: "How did today go?" — greeting only, never evaluative.

Stats block: today's actual vs target as two `stat tile`s side by side. Estimated totals carry `~`.

Then the single action: "Tomorrow's number" with a stepper-and-field row, **pre-filled from the curve** (never from today's actual count). Below it `footnote`: "Suggested: N".

Primary: "Confirm". Confirming the suggested value must be one tap and must change nothing in the plan.

**Adjustments apply to tomorrow only, in both directions.** A `footnote` under the field states this plainly — *"Changes tomorrow only. Your plan stays the same."* — because the behaviour must be predictable and the user should never be surprised to find the curve back the day after. There is **no** large-drop confirmation sheet; a single-day change needs no guard.

To change the plan itself the user must take an explicit action: accept the re-anchor offer when it appears, or use **Adjust baseline** in Settings. Both require a deliberate confirmation.

### 8.6 Progress
Single question at top as `title1`: "Am I gradually vaping less?"

**Chart card** (`radiusLG`, ~260pt): 7–14 day trend. Actual-use line `primaryBright` 2pt with point markers — **filled = exact, hollow = estimated**. Target line `inkTertiary` 1.5pt dashed. Under-target days marked with a small `outcomeGood` dot beneath the axis. Days with no entries render as a **gap in the line** and are never marked under-target. Legend below chart in `footnote`, three items, including the hollow-marker key.

Weekly change card beneath: `title1` "about 18% fewer" + `footnote` "than last week", with `EstimateBadge`. Zero-denominator and <7-day states show copy, never a number.

Two secondary `stat tile`s side by side: average gap between sessions, cravings delayed this week.

No streak component exists anywhere on this screen or in the codebase.

### 8.7 Craving → Delay → Outcome
**Log:** persistent `accent` button on Today ("I'm having a craving") → immediate sheet, no intermediate screen.

**Duration:** four capsule chips (2/5/10/15 min), 5 preselected. Primary: "Start".

**Timer:** takes over the screen. `accentTint` background. Large ring (`radiusFull`, 4pt, `accent`) with remaining time in `heroNumeral` monospaced. Mascot below, breathing slowly. One `callout` line of steady copy. Secondary: "I'm done waiting" — never styled as failure or as an escape.

**Outcome:** "Did the craving pass?" Two equal-weight buttons: "It passed" (`primary`) and "I vaped" (`secondary` — identical size, no red, no shrinking). Both are one tap and dismiss immediately. The "I vaped" path shows no mascot, no message, no follow-up — it silently logs and returns. Neutrality here is the entire point.

### 8.8 Settings
Grouped `surface` list on `canvas`, `radiusMD` sections. Rows: Adjust baseline · Delay length · Export data (JSON / CSV → share sheet) · About · Delete all data (`destructive`, confirmation required).

Export section carries the positioning line as `footnote`: "Your data stays on your device unless you choose to export it."

---

## 9. Open decisions

1. **Dark mode is out of scope for MVP.** Tokens are named semantically so it can be added, but no dark values are specified and the warm canvas needs real design attention to translate. Flagging rather than half-doing it.
2. ~~The mascot asset does not exist yet~~ — **RESOLVED (iteration 3).** The four-state sheet is approved (`design-references/mascot.png`) and the production task is specified at plan §E-M, scheduled in Phase 1. Remaining sub-decision: whether `settled` is visually distinct enough from `neutral` to justify a separate asset. If not, ship `neutral` in its place — `PuffleyMascot` degrades with no code change.
3. **`outcomeOver` (`#A8907C`) is the riskiest colour here** — it must read as "noted" not "warning" while still clearing 4.5:1. Worth one round of eyes on device.
4. ~~Adjust-baseline placement conflicts with the plan~~ — **RESOLVED (iteration 3).** **Adjust baseline lives permanently in Settings. There is no seven-day time gate.** The plan's R-2a and Risk 4 now say the same thing; the earlier "first 7 days" scoping is withdrawn in both documents. It is one of exactly two paths that can change the taper plan, and it requires an explicit confirmation.
5. Tab bar assumes three destinations; if Cravings gets cut under time pressure, Today absorbs its entry point with no layout change.
