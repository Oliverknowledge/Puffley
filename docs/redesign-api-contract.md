# Redesign API Contract (frozen) — Wave 1: Design System + Motion + Onboarding

Derived from `docs/ui-spec-v2.md`. Frozen by the orchestrator before agents launch. **Scope of this wave: design-system/motion tokens (Agent A) + the 10-step onboarding narrative (Agent B).** Propagation to Today/Reflection/Progress/Cravings/Export/Settings is a **later wave**, not this one.

## 0. Non-negotiables
- No new product features. Domain, persistence, exports, and their tests unchanged.
- New onboarding inputs (context, motivation) are **ephemeral `OnboardingState` fields** — not persisted, not exported.
- Projections use existing `TaperCurve` + ×365 arithmetic only.
- `complete()` persists the **same `TaperPlan`** as today.
- Every non-onboarding test stays green. Onboarding **flow/UI** tests update to the new flow (Agent C); domain tests (BaselineRules, TaperCurve, …) are untouched.

## 1. Ownership map (non-overlapping)

| Owner | Files |
|---|---|
| **Orchestrator** | `docs/ui-spec-v2.md`, this contract, the compiling **skeleton** committed to the redesign branch (tokens + component stubs), `Puffley/PuffleyApp.swift` (debug `-onboardingStep` mapping + routing) at integration, integration, simulator review, report |
| **Agent A — design system + motion** | `Puffley/DesignSystem/**` only: `Theme.swift` (Palette additions), `Typography.swift`, `Spacing.swift`/`Radius`, new `Motion.swift`, and components `BottomCTABar`, `SelectableCard`, `SegmentedCardGroup`, `MultiSelectGrid`, `LargeNumberField`, `ProjectionNumber`, `StatReveal`, revised `OnboardingProgressBar`, `PrimaryButton`/`SecondaryButton`/`TertiaryButton`, `BaseCard`/cards. Polishes the skeleton bodies to premium quality. |
| **Agent B — onboarding** | `Puffley/Features/Onboarding/**` only: `OnboardingStep.swift`, `OnboardingState.swift` (add ephemeral fields + projection helpers), `OnboardingFlowView.swift`, and the 10 step views under `Views/`. Consumes Agent A's component APIs. |
| **Agent C — validation** (after integrate + build) | Updates `PuffleyTests/Onboarding/**` flow/UI tests to the new flow; adds motion/accessibility/reduce-motion coverage; runs the full suite + simulator validation matrix. Does not touch domain tests. |

A edits only `DesignSystem/`; B edits only `Features/Onboarding/`; disjoint. Orchestrator commits the skeleton to the branch first so B compiles against A's frozen signatures.

## 2. Frozen token APIs (Agent A; skeleton on branch)

```swift
// Motion.swift — reusable motion tokens; every animated call site reads
// @Environment(\.accessibilityReduceMotion) and degrades to instant.
public enum Motion {
    public static let press = Animation.spring(response: 0.25, dampingFraction: 0.7)      // + scale 0.97
    public static let control = Animation.spring(response: 0.35, dampingFraction: 0.8)
    public static let progress = Animation.spring(response: 0.4, dampingFraction: 0.9)
    public static let pageEntrance = Animation.easeOut(duration: 0.35)                    // + offset 12→0, opacity
    public static let mascotCrossfade = Animation.easeInOut(duration: 0.4)
    public static let countUpDuration: Double = 0.9
    public static let staggerStep: Double = 0.04
}
// View helpers (reduce-motion aware):
public extension View {
    func pressable() -> some View            // scale 0.97 on press via ButtonStyle or gesture
    func pageEntrance(_ isVisible: Bool) -> some View
    func onboardingHaptic(_ kind: PuffleyHaptic) -> some View   // .selection / .commit
}
public enum PuffleyHaptic { case selection, commit }
```

New tokens: `Palette.scrim`, `Palette.selectedBorder`; `Radius.card = 24`, `Radius.control = 20`, `Radius.chip = 16`, `Radius.pill = 999` (keep v1 `xs/sm/md/lg/xl/full` as deprecated aliases so existing screens compile); `Typo.displayXL`, `Typo.bodyEmphasis`. `heroNumeralFont()` unchanged.

## 3. Frozen component APIs (Agent A; skeleton compiles, A polishes)

```swift
// Pinned bottom action area. Content scrolls under it.
struct BottomCTABar<Secondary: View>: View {
    init(primaryTitle: String, isEnabled: Bool = true, isLoading: Bool = false,
         primaryAction: @escaping () -> Void, @ViewBuilder secondary: () -> Secondary = { EmptyView() })
}

// Single selectable card (rest/selected/pressed/disabled + checkmark + selection haptic).
struct SelectableCard: View {
    init(title: String, subtitle: String? = nil, systemImage: String? = nil,
         isSelected: Bool, isEnabled: Bool = true, action: @escaping () -> Void)
}

// Pace-style single-select group of SelectableCards.
struct SegmentedCardGroup<Option: Hashable>: View {
    init(options: [Option], selection: Binding<Option>,
         title: (Option) -> String, subtitle: (Option) -> String)
}

// 2-col multi-select grid (context, motivation). Selection is a Set.
struct MultiSelectGrid<Option: Hashable & Identifiable>: View {
    init(options: [Option], selection: Binding<Set<Option>>,
         title: (Option) -> String, systemImage: (Option) -> String?)
}

// Large numeric entry (baseline) with keypad + sunken well.
struct LargeNumberField: View {
    init(text: Binding<String>, placeholder: String, isFocused: FocusState<Bool>.Binding)
}

// Count-up projection numeral with ~ prefix + unit + EstimateBadge. Reduce-motion → jumps.
struct ProjectionNumber: View {
    init(value: Int, approximate: Bool = true, unit: String? = nil)
}

// A projection line/card: label + ProjectionNumber + optional footnote.
struct StatReveal: View {
    init(label: String, value: Int, unit: String? = nil, footnote: String? = nil, approximate: Bool = true)
}

// Revised: segmented, animated fill.
struct OnboardingProgressBar: View { init(step: Int, of total: Int) }
```

All controls: ≥44pt targets, immediate feedback, `Motion.press`, no double navigation. `EstimateBadge` reused unchanged.

## 4. Onboarding domain shape (Agent B)

```swift
public enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome, currentUse, context, motivation, badNews, goodNews, pace, planReveal, permission, completion
    // progressIndex: currentUse=1 … pace=6 (the six substantive input steps); nil otherwise.
    // showsProgressBar, progressTotal = 6. canGoBack: false for welcome, badNews, goodNews, completion.
}
```

`OnboardingState` gains **ephemeral** published fields (never persisted): `selectedContexts: Set<UsageContext>`, `selectedMotivations: Set<Motivation>` (+ their option enums, onboarding-scoped). Existing fields/logic (baselineText, pace, estimate helper, `complete()`, `advance()/goBack()`, validation) unchanged. `complete()` still writes the same `TaperPlan`.

Projection helpers (pure, ephemeral, in Onboarding — compute from existing inputs):
- `annualPuffs = baseline * 365` (bad-news).
- `fourWeekTarget = TaperCurve.fourWeekPreview(baseline:pace:)` and `dailyReduction = baseline - fourWeekTarget` (good-news/plan-reveal).
- `preview(step:...)` factory extended to seed the new steps for #Preview/debug.

## 5. Orchestrator integration
- Update `PuffleyApp.swift` `-onboardingStep` debug mapping to the new cases (welcome|currentUse|context|motivation|badNews|goodNews|pace|planReveal|permission|completion) so simctl can reach each screen tap-free.
- Onboarding is already routed (`OnboardingFlowView(state:)`); the flow-internal changes are B's. Verify completion → Today (the v1 resolveTarget fix stands; Progress must build).
- Add a smooth cross-fade on the loading→onboarding→today destination switch if cheap; not required.

## 6. Acceptance (Agent C + orchestrator)
Debug + Release build; full suite green (domain tests unchanged; onboarding flow tests updated). Simulator validation matrix (ui-spec-v2 §11) with real screenshots at SE + 17 Pro, default + accessibility XXL, Reduce Motion on/off. **Not done unless the full onboarding flow finishes and Today opens without crash or blank state.**

Do not propagate to other screens in this wave. Do not auto-clean worktrees.
