# Puffley UI Spec v2 — Product-Polish Redesign

Directional inspiration: **Opal** (onboarding pacing, narrative questions, personalised projection, bad-news/good-news reveal, bottom-fixed CTA + progress) and **Cal AI** (typography hierarchy, neutral surfaces, rounded cards, density, segmented controls, input treatment, premium polish). No branding, exact screens, or proprietary assets are copied.

Supersedes the visual sections of `docs/ui-spec.md`. The taper **product** (Today, Reflection, Progress, Cravings, Export) is unchanged in behaviour — this is a visual/interaction/onboarding-narrative redesign only.

## 0. Hard constraints (do not violate)

- **No new product features.** Domain logic, persistence, exports, and their tests are preserved unchanged.
- The new onboarding steps (usage context, motivation) collect **ephemeral state only** — held in `OnboardingState`, used to personalise copy, **never persisted, never exported**.
- Projections are computed from the **existing** inputs (baseline, pace) via the **existing** `TaperCurve` plus simple arithmetic (×365). No new domain types, no new stored fields.
- Completion persists the **same `TaperPlan`** (anchorValue, anchorDate, weeklyReductionRate, floorTarget) as today. All non-onboarding tests stay green; only onboarding **navigation** tests update to cover the new flow.
- Keep the app light-appearance only, on-device, no network.

## 1. Design principles

Premium · calm · modern · supportive · young-adult · visually confident · non-clinical · non-punitive. Concretely: **editorial headings, generous whitespace, few labels, one clear action per screen, quiet colour, honest numbers without shame.** It must not read as a component gallery — every screen has a point of focus and a rhythm.

## 2. Colour (retained from v1 — already calm & non-punitive)

Keep `Palette` values. Usage rules refined:
- **Canvas** `#FAF8F5` everywhere; **surface** `#FFFFFF` cards; **surfaceSunken** `#F2EFEA` inputs/segments.
- **primary** `#17726A` for the single primary action and selected states; **primaryTint** `#E6F2F0` for selected card fills.
- **accent** `#E9925E` reserved for mascot warmth and the craving channel only — never a general highlight.
- **No red/orange in any outcome or projection.** Bad-news uses `inkPrimary`/`inkSecondary` on canvas, never `destructive`/`outcomeOver` as alarm. `destructive` stays for irreversible data actions only.
- New token needed: `Palette.scrim` (rgba black 0.04) for the fixed-CTA top hairline/blur edge, and `Palette.selectedBorder` = `primary` (alias for clarity). (Agent A adds tokens; see contract.)

## 3. Typography — stronger, editorial

Every style stays a **text-style-anchored, Dynamic-Type-scaling** `Font` (the v1 fix stands). New/《revised》 scale (default-size point sizes):

| Style | Face / Weight | Size | Anchor | Use |
|---|---|---|---|---|
| `heroNumeral` | Rounded Bold | 64 (capped scale) | .largeTitle | Today count, projection numerals |
| `displayXL` 《new》 | Rounded Bold | 40 | .largeTitle | Onboarding editorial headings ("How much do you vape now?") |
| `display` | Rounded Bold | 32 | .largeTitle | Screen hero titles |
| `title1` | Rounded Semibold | 28 | .title | Section heads |
| `title2` | Rounded Semibold | 22 | .title2 | Card titles |
| `headline` | Text Semibold | 17 | .headline | Row titles, emphasis |
| `body` | Text Regular | 17 | .body | Primary copy |
| `bodyEmphasis` 《new》 | Text Medium | 17 | .body | Lead paragraphs under headings |
| `callout` | Text Regular | 16 | .callout | Secondary copy |
| `subhead` | Text Medium | 15 | .subheadline | Labels above values, chip text |
| `footnote` | Text Regular | 13 | .footnote | Captions, approximation notes, chart axes |
| `caption` | Rounded Medium | 12 | .caption | Badges, pills, progress step |
| `buttonLabel` | Rounded Semibold | 17 | .headline | Buttons |

Editorial headings (`displayXL`) are left-aligned, 2–3 lines, high contrast (`inkPrimary`). Lead copy `bodyEmphasis`/`inkSecondary`. **Max three type sizes per screen.**

## 4. Surfaces, cards, radii, borders, shadows

- **Radii:** `Radius.card = 24`, `Radius.control = 20`, `Radius.chip = 16`, `Radius.pill = 999`. (Consolidates v1's xs..xl to the 20–28 band the brief asks for; keep old tokens as deprecated aliases so nothing breaks.)
- **Cards:** `surface` fill, `1px hairline` border, **restrained** shadow `black 0.04, radius 12, y 4` (softer than v1's 0.06/8/2). Content padding `Space.s5` (20).
- **Inputs / segments:** `surfaceSunken` fill, no border at rest, `primary` 1.5px border when active/selected, `Radius.control`.
- **Selectable cards** (context/motivation/pace): `surface` at rest with hairline; selected → `primaryTint` fill + `primary` 1.5px border + trailing checkmark. 56pt min height, full width or 2-col grid.

## 5. Layout & navigation

- **Fixed bottom CTA area** (`BottomCTABar`): pinned to the safe-area bottom on every onboarding screen and every screen with a primary action. Canvas background with a top hairline + subtle upward fade (`scrim`). Holds the primary button (full width minus `Space.s5` margins, 56pt) and, when relevant, a secondary text button beneath. Content above scrolls under it.
- **Top bar** (onboarding): a slim **segmented progress indicator** (see §6 motion) + a back chevron (44pt target) when `canGoBack`. No large nav titles in onboarding — the editorial heading is the title.
- **Content**: single scroll region between top bar and CTA bar, `Space.s5` horizontal margins, left-aligned. Generous top space before the heading.
- Fewer labels: rely on the heading + one lead line; avoid redundant field labels when a placeholder suffices.

## 6. Motion system (tokens + rules)

Reusable tokens (Agent A owns `Motion`):
- `Motion.press` — scale **0.97**, `spring(response: 0.25, dampingFraction: 0.7)` on press.
- `Motion.control` — `spring(response: 0.35, dampingFraction: 0.8)` for selection fills/toggles.
- `Motion.pageEntrance` — opacity 0→1 + vertical offset **+12→0**, `easeOut 0.35`, applied on step appear.
- `Motion.selection` — fill + border cross-fade + checkmark scale 0.6→1 over `Motion.control`.
- `Motion.progress` — segmented indicator fill advances with `spring(response: 0.4, dampingFraction: 0.9)`.
- `Motion.stagger` — child cards enter with 40ms incremental delay (cap 6).
- `Motion.countUp` — projection numerals count from 0→value over 0.9s `easeOut` (respects Reduce Motion → jump to value).
- `Motion.mascotCrossfade` — 0.4s opacity cross-fade between mascot states.

**Rules:** every motion checks `@Environment(\.accessibilityReduceMotion)` — when on, all of the above degrade to an instant state change (no offset, no count-up, no stagger). No bounce-heavy/childish motion. **No confetti.** No animation delays user input (CTAs are tappable immediately; entrance is decorative only). Haptics (`UIImpactFeedbackGenerator`/`UISelectionFeedbackGenerator`) fire **only** on meaningful selection (`.light` selection) and commit (`.medium` on Continue/complete) — never on scroll or passive transitions.

## 7. Component inventory (reusable APIs — frozen in the contract)

Agent A builds/《revises》 in `Puffley/DesignSystem/`:
- `BottomCTABar` 《new》 — pinned primary (+ optional secondary) action bar.
- `OnboardingProgressBar` 《revise》 — segmented, animated fill, N of M.
- `SelectableCard` 《new》 — icon + title (+ optional subtitle), rest/selected/pressed/disabled states, checkmark, haptic on select.
- `SegmentedCardGroup` 《new》 — the pace selector: 3 stacked `SelectableCard`s, single-select, explanatory subtitle each.
- `MultiSelectGrid` 《new》 — 2-col grid of `SelectableCard`, multi-select (context, motivation).
- `LargeNumberField` 《new》 — the puff-count input: big rounded numeral, stepper affordances, keypad, `surfaceSunken` well.
- `ProjectionNumber` 《new》 — count-up numeral + `~` approximation prefix + unit label + `EstimateBadge`.
- `StatReveal` 《new》 — a projection line/card (label + `ProjectionNumber` + footnote).
- `PrimaryButton`/`SecondaryButton`/`TertiaryButton` 《revise》 — adopt `Motion.press`, loading + disabled states, 56pt/44pt targets.
- `Card`/`BaseCard` 《revise》 — new radius/shadow.
- `Typo`, `Palette`, `Space`, `Radius`, `Motion` token revisions.

Every interactive control must expose: **pressed, selected, disabled, loading, error** states, ≥44pt target, immediate feedback, and must not double-fire navigation.

## 8. Onboarding narrative (10 steps)

`OnboardingStep` becomes: `welcome, currentUse, context, motivation, badNews, goodNews, pace, planReveal, permission, completion`. The segmented progress indicator spans the six-screen setup arc **`currentUse`→`pace`** (currentUse=1 … pace=6), so the two projection reveals (badNews=4, goodNews=5) carry the bar continuously rather than making it flicker away and back; welcome, planReveal, permission, and completion (intro + payoff/finish screens) show no counter. Back allowed except on welcome, the two projections (one-way reveals), and completion.

1. **Welcome** — mascot `neutral` (cross-fades in). `displayXL` "A calmer way to vape less." Lead: gradual reduction, at your pace, private. CTA "Get started" (commit haptic). No progress bar.
2. **Current use** — heading "How much do you vape now?" Lead: "A rough number is fine." `LargeNumberField` (baseline, 1–500, keypad). `TertiaryButton` "Help me estimate" → expands `estimateTimesPerDay × estimatePuffsPerTime` (bounded 1–50 each) into the field. CTA "Continue" disabled until valid. (Baseline logic unchanged.)
3. **Usage context** — heading "When do you usually reach for it?" `MultiSelectGrid` of fast cards: Mornings, After meals, Work/study, Socialising, Boredom, Stress, Driving, Winding down. Multi-select, optional. CTA "Continue" always enabled ("Skip" affordance not needed — Continue works with none). Ephemeral.
4. **Motivation** — heading "What do you want back?" `MultiSelectGrid`: Health, Money, Control, Sport/fitness, Confidence, Freedom. Multi-select, optional. Ephemeral. Used to personalise good-news copy.
5. **Bad news projection** — heading "At this rate, that's…". `ProjectionNumber` counts up to **~ baseline × 365** puffs/year ("about 21,900 puffs a year"). Only *if inputs support it* (they don't collect price/pod size) show nothing further — **do not invent** pods/spend. Approximation language, `EstimateBadge`. Calm, factual — no shame, no red. One-way; CTA "I want to change that".
6. **Good news projection** — heading "Here's what changing could look like". Show the taper's effect from existing math: e.g., "In 4 weeks, your daily number could be around **~N**" (from `TaperCurve.fourWeekPreview(baseline, pace)` — but pace not chosen yet, so use Steady as the illustrative default and note "you'll pick your pace next"), and "That's about **~M fewer** a day". Optionally weave one selected motivation ("More control, less autopilot."). No health promises. CTA "Choose my pace".
7. **Pace** — heading "How fast do you want to go?" `SegmentedCardGroup`: Gentle (5%/wk) · Steady (10%/wk) · Faster (15%/wk), each with a plain-language weekly-reduction line and the resulting 4-week preview. Steady preselected. CTA "Continue".
8. **Plan reveal** — heading "Your plan is ready." Mascot `settled` (cross-fade). `StatReveal` trio: **Starting point** (baseline), **First target** (day-0 = baseline; "tomorrow: N−k"), **Projected in 4 weeks** (`fourWeekPreview`). Count-up on appear. Strong CTA "Start tracking".
9. **Permission / privacy** — heading "Private by default." Body: everything stays on your device; export only if you choose. A single notification-permission ask framed usefully ("A gentle nudge for your daily check-in?") with "Maybe later". This is the *contextually useful point* for the notification request. Privacy string verbatim retained. CTA "Continue".
10. **Completion** — brief mascot `settled`/`resting` cross-fade + "You're all set." Saves the plan **atomically** (`complete()` unchanged: save + markComplete) then routes to Today with a smooth cross-fade — **no crash, no blank intermediate state** (the v1 resolveTarget fix stands; verify Progress builds).

Ordering note: permission at step 9 keeps the notification ask *after* the user is invested (post plan-reveal), per the brief's "contextually useful point."

## 9. Mascot usage (sparing)

Only: **welcome, plan reveal, craving flow, completion.** Never beside a consumption count or in the bad-news projection. Cross-fade between states (`Motion.mascotCrossfade`). Always `.accessibilityHidden(true)` with meaning duplicated in text.

## 10. Propagation (after onboarding is verified)

Apply the visual system (type, cards, radii, CTA bar, motion press/entrance, icon treatment) to **Today, Reflection, Progress, Cravings, Export, Settings** without changing their logic. Today keeps no-mascot rule; outcomes keep no red/orange; Progress chart keeps its clamped Dynamic-Type range. Fixed-CTA bar adopted where a primary action exists (Reflection "Confirm", Settings none). This is workflow step 6 — a separate wave once onboarding passes simulator validation.

## 11. Validation matrix (Agent C + orchestrator)

Clean-install onboarding end-to-end; every choice state (empty/selected/multi/invalid baseline/estimate-expanded); smallest width (SE 320) and iPhone 17 Pro; default text size and accessibility XXL; Reduce Motion on/off; keyboard presentation & dismissal; back navigation; restart mid-onboarding (relaunch before completion → resumes at welcome, nothing partial saved); completion routing to Today; relaunch after completion (plan persists, Today+Progress build). Real simulator screenshots recorded. **Completion is not "done" unless the full flow finishes and Today opens.**
