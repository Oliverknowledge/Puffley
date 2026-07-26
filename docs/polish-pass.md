# Puffley Premium Polish Pass (wave 3) — brief & ownership

Goal: make Puffley feel like a top-tier App Store Health & Fitness app by **increasing perceived quality without changing the product**. No new features, no product-logic changes, no AI/network/accounts/payments/widgets/sessions. This is an audit-and-refine pass over the already-built v2 system (`docs/ui-spec-v2.md`).

## Guardrails (all agents)
- **No product logic / state / persistence / export changes.** View, styling, motion, copy, and shared-component internals only.
- **No new features or product concepts.** No new screens, no new data.
- Preserve every hard invariant: no red/orange in any outcome path; no mascot on Today or the "I vaped" path; estimate distinction (`~` + `EstimateBadge`, filled/hollow chart points); gap-not-zero chart rendering; the Progress chart's `.dynamicTypeSize(...xLarge)` clamp; the non-punitive craving outcome.
- **Every animation respects `@Environment(\.accessibilityReduceMotion)`** and degrades to instant.
- **Keep all 346 tests green.** Do not edit tests to force a pass — if a test fails, the change broke an invariant; fix the view. (Agent C may ADD tests.)
- Keep public component APIs stable (additive only) so A and B can work in parallel.

## Ownership (non-overlapping — A & B run in parallel)
| Owner | Dir | Focus |
|---|---|---|
| **Agent A** | `Puffley/DesignSystem/**` | **Motion system + design-system consistency.** Unify the animation language (spring tokens applied everywhere: button press, card/sheet transitions, progress bar, counters, selection, loading, mascot cross-fade). Audit + fix inconsistent radii/spacing/shadows/borders/icon sizing/typography hierarchy across shared components. Bake interaction states into shared controls: pressed / disabled / loading / focus-appropriate, with proper haptics. Ensure one coherent shadow scale, one radius scale (`.card/.control/.chip/.pill`), consistent icon treatment. |
| **Agent B** | `Puffley/Features/**` | **Onboarding pacing + interaction polish + microcopy + empty states.** Onboarding: smoother question-to-question transitions, lower cognitive load, conversational (not form-like) copy, better personalised reveal + final plan presentation. All features: per-screen alignment/padding/safe-area polish, remove abrupt interactions (add entrance/press/haptics via A's components), improve **every empty state** so a zero-data screen still feels useful, and a **microcopy sweep** (shorter, friendlier, premium, no repetition) across every user-facing string. |
| **Agent C** (after integrate) | `PuffleyTests/**` + report | **Accessibility + performance + visual QA + App Store audit.** Re-run the accessibility audit (Dynamic Type to AX5, VoiceOver labels/traits, Reduce Motion, contrast, ≥44pt hit targets). Code-audit performance (unnecessary redraws / body recomputation / animations / state updates / layout thrashing) and flag/fix low-risk wins. Full simulator visual QA (SE + 17 Pro, default + AX5). Produce the "still feels like an MVP" list with fixes applied where possible. Add regression/accessibility tests as needed. |

## Workflow
Orchestrator freezes this brief, creates worktrees, launches A + B in parallel, integrates both into `redesign/wave3`, verifies build + full suite + simulator, then launches C. Orchestrator owns `PuffleyApp.swift` (nav/tab-bar/transition polish), integration, and any cross-cutting fix an agent flags.

## Acceptance
Debug + Release green; 346+ tests pass; every screen visually QA'd at default + AX5 on SE + 17 Pro; motion is consistent and Reduce-Motion-safe; no invariant regressions; a written before/after + remaining-gaps report. **Stop only when Puffley feels substantially more premium.** Not done if any hard invariant regressed or the flow doesn't reach Today.
