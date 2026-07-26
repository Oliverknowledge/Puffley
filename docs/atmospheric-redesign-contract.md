# Puffley Atmospheric Redesign — Design Contract

Phase goal: raise Puffley from "polished but generic wellness template" to a
**recognisable, memorable product with one signature moment**, without weakening
safety, evidence-gating, crisis handling, fail-closed behaviour, privacy, or
accessibility. No location/HealthKit/community/money features this phase.

---

## 1. Chosen direction — "Puffley perceives your weather" (Atmospheric)

A craving is a **temporary change in atmosphere** — it builds, peaks, and passes.
The cloud mascot stops being a decorative sticker and becomes the product's
**state language**: the whole screen has weather, and the weather *clears* as the
person creates space before acting.

### Why it won (scored vs two alternatives)

| Direction | Ownable | Emotionally apt | Memorable | A11y-safe | Impl. risk | Product-fit | Total |
|---|---|---|---|---|---|---|---|
| **A. Atmospheric / weather** | 5 | 5 | 5 | 4 | 4 | 5 | **28** |
| B. Editorial "Field Journal" (ink-on-paper, serif, hairline rules, reconstructed-record) | 4 | 4 | 4 | 5 | 5 | 4 | 26 |
| C. Bold "Duolingo-style" character app (saturated brand, chunky, gamified) | 3 | 2 | 5 | 3 | 3 | 2 | 18 |

- **B (Editorial)** is strong and low-risk — its "reconstructed record" language
  fits Replay/provenance beautifully — but it is emotionally cool and doesn't
  exploit the single biggest owned asset (a *cloud* mascot). We **borrow its
  typographic discipline** (a serif display voice) into A.
- **C (Bold/gamified)** is memorable but wrong for addiction/craving: gamifying a
  relapse is punitive-adjacent and trivialising. Rejected on emotional fit + safety.
- **A wins decisively** (not a tie — no user decision needed): the metaphor is
  native to the one asset nobody else has, it makes the craving moment the
  emotional centre, and "the storm passes" is literally the therapeutic message.

### Safety of the metaphor
Weather is **non-punitive and non-catastrophic**: a lapse is "cloudy, and it
clears" — never a storm-as-punishment. No lightning/thunder alarm imagery in
outcome paths. Overcast ≠ failure; it's just current weather.

---

## 2. Visual system

### 2.1 Atmosphere (the signature identity)
A new `Atmosphere` token set + `AtmosphericBackground` view replaces flat
`Palette.canvas` on the emotionally-loaded surfaces (Today hero, craving flow).
Named sky states, each a vertical gradient:

- `clear` — calm dawn cream→soft sky; default/under-target.
- `building` — warmer, lower light; pressure rising.
- `overcast` — cool desaturated grey-blue; inside a craving.
- `clearing` — overcast lifting toward `clear`; **the delay animates across this**.
- `night` — deep calm; late/rest.

Ambient motion: a single, very slow (>=20s) opacity/parallax drift on a soft
light bloom — never distracting, always **Reduce-Motion → static**. Non-hero
utility surfaces (Settings, Progress lists) keep `Palette.canvas` for legibility.

### 2.2 Typography — a serif display voice (borrowed from direction B)
Current: SF Pro Rounded for everything (flagged generic). Change: **editorial
headlines/hero titles → the system serif (New York), `design: .serif`.** Numerals
stay SF Rounded (friendly, monospaced). Body stays SF Text. This is:
- **legally shippable** (system font, no bundling), **Dynamic Type preserved**
  (still `Font.system(_:design:weight:)`), crisp at all sizes.
- genuinely differentiating: ~no iOS wellness app uses a serif — it reads as
  *considered and human*, matching Puffley's careful voice.
- **restrained**: serif only for `display`, `displayXL`, `title1`. Cards, rows,
  buttons, captions unchanged. New token: `Typo.serifTitle` / applied via existing
  display tokens.

### 2.3 Card / surface language
Keep the 24/20/16 radius band. Soften the "stacked white cards on cream" read on
hero surfaces by letting cards float on atmosphere with a softer hairline; utility
lists unchanged. No new radii, no new shadows beyond one soft ambient card shadow
token.

---

## 3. Signature interaction — "Weather it" (the craving delay)

The timed pause becomes the moment judges remember and users value.

**Timeline (default, ~5 min pause):**
1. Enter: sky is `overcast`, cloud mascot `.attentive`, low. Copy: "This will pass."
2. Breathe: mascot + soft halo expand on inhale (4s), hold (2s), contract on a
   longer exhale (6s) — existing cadence. **Breath-synced haptics**: a gentle
   light tap at the start of each inhale and exhale (opt-out under Reduce Motion /
   respects the "two meaningful haptics" rule by using `.selection` sparingly —
   capped to breath transitions, never per-frame).
3. Progress: as the countdown runs, the background **crossfades `overcast →
   clearing → clear`** proportional to elapsed/total. The sky literally lifts.
4. Complete: sky `clear`, mascot settles to `.settled`, one commit haptic.

**User control / interruption:** "I'm done waiting" always present and immediate
(unchanged). Releasing early → straight to outcome, no guilt copy. Scene state is
derived from `state.remaining`, so backgrounding/returning re-derives correctly.

**Still vaped:** outcome path is unchanged and non-punitive; the sky doesn't
"storm." Weather stays calm.

**Reduce Motion fallback (first-class):** no breathing pulse, no crossfade
animation — instead the sky is set to a **discrete** stage keyed to progress
(overcast <33%, clearing <66%, clear >=66%) with instant swaps, and the copy
"Breathe slowly, in and out." Fully legible, no motion.

**Demo-safe:** deterministic from the timer; no network; works offline; the
clearing is visible within the first ~20s so a judge sees it move.

---

## 4. Dense-surface redesigns

### 4.1 Personal Patterns — kill duplication
Today the overview paragraph can restate a finding-card sentence. Rule:
- **Overview = synthesis** (one calm sentence about the whole picture), never a
  finding sentence verbatim.
- **Cards = proof** (the specific observation + coverage + how-calculated).
- Stronger visual grouping: observation (primary serif-ish weight) → coverage chip
  (confidence) → disclaimer (footnote) with clear rhythm. No chart dashboard.
- Copy owns dedup: `PersonalPatternsCopy` should not emit an overview equal to a
  finding sentence; the view additionally guards against an exact match.

### 4.2 Prepare with Claude — from settings-form to staged
Currently one long scroll of chips/menus (offset, delay, first move, environmental,
coping) — reads as configuration. Restage into a calm **progressive disclosure**:
1. **Insight** ("What Puffley noticed") — lead, quiet.
2. **The plan, as a sentence** — Claude's proposal shown as prose first ("Start 15
   min before, pause 5 min, sip water, and tell yourself …"), not five controls.
3. **Adjust** — a single "Adjust" affordance reveals the chips/menus (the existing
   controls, unchanged logic) for those who want them. Most users just Save.
4. **Why** — evidence + observation-not-proof, collapsed.
Fewer visible choices at rest; same underlying editable model.

### 4.3 Craving Replay — readable in <5s
Keep provenance (safety-critical). Reduce density: tighter rows, a leading
**provenance glyph** per source, more vertical rhythm, the disclaimer once. Reads
as *reconstructing a moment*, not a legal report.

---

## 5. AI provenance — a consistent visual signature (Phase 6)
Extract Replay's fact/interpretation language into ONE shared treatment
(`Provenance`): a source → (glyph, tint, weight, container) mapping, reused across
Replay, Personal Patterns ("observation, not proof"), and the Claude plan ("Why
this was suggested"). App-recorded fact = solid/full ink. User words = quoted,
secondary. Claude reading = tentative, dashed/muted. No chat bubbles, no Claude
logo as decoration, no unsupported intelligence claims.

---

## 6. Product-value classification (Phase 7 guardrail)
- Atmosphere identity — memorability **+** comprehension (weather encodes state). Keep.
- Serif voice — memorability + trust (considered). Keep, low effort.
- Signature "Weather it" — **user outcome** (active coping) + memorability + demo. Keep.
- Patterns dedup — comprehension. Keep.
- Prepare staging — comprehension + trust. Keep.
- Shared provenance — trust. Keep.
- (Rejected as theatre: animated weather on every utility screen; lightning;
  gamified streaks; parallax on Settings.)

---

## 7. Implementation plan & ownership

**Critical (foundation — build & verify first, orchestrator/Agent A):**
1. `Atmosphere.swift` (tokens + `AtmosphericBackground`, Reduce-Motion aware).
2. Serif display voice in `Typo`.
3. Motion tokens for ambient drift + breath haptic.

**Critical (signature — Agent B, on the foundation):**
4. "Weather it" delay: `BreathingPacer` + `RunningView` rework + Reduce-Motion stages.
5. Today atmospheric hero recomposition.

**High ROI (Agent C, non-overlapping feature files, after foundation compiles):**
6. Personal Patterns dedup + grouping.
7. Prepare with Claude staging.
8. `Provenance` shared component + apply to Replay/Patterns/Plan.

**Validation:** SE + large device, default + XXL, Reduce Motion, VoiceOver,
Debug + Release, full suite, screenshot matrix, re-judge.

**Kill:** custom bundled font (no licensed file available; serif system font
achieves the voice with zero risk); weather on every screen; any gamification.

Non-overlap: A/B touch DesignSystem + Today + Craving/Views. C touches
Recovery/PersonalPatterns + ClaudePlanner/Views + Craving/Replay/Views + a new
shared `DesignSystem/Provenance.swift`. Shared token files (`Theme`, `Typo`,
`Atmosphere`) are frozen by A before C starts.
