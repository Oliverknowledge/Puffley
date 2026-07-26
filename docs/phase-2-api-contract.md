# Phase 2 — Frozen Public API Contract (Onboarding)

**Status:** FROZEN. Agreed before agent launch.
**Purpose:** Agent A builds onboarding UI against state and domain types Agent B has not written yet. This is the interface they meet at. If an implementation disagrees with this file, the implementation is wrong.
**Change control:** orchestrator only.

Values come from `docs/ui-spec.md` §8.1–8.3 and the plan's Onboarding acceptance criteria. This file fixes **names and signatures**.

---

## Scope decision (recorded)

Phase 2 ships **five screens**: Welcome → Privacy → Baseline → Pace → Completion.

Three items from the original Phase 2 request were **excluded** because they reverse settled decisions:
- **Motivation selection** — absent from plan and spec; no downstream consumer.
- **Usual vaping-pattern questions** — R-2 resolved *"No questionnaire."*
- **Notification explanation/setup** — R-5 requests permission lazily at first delay-timer start; the timer works fully if denied.

Welcome and Completion are additions that contradict nothing settled.

**Progress bar counts the three substantive steps only: Privacy 1/3, Baseline 2/3, Pace 3/3.** Welcome and Completion show no progress bar.

---

## Inherited Phase 1 gap (important)

`Puffley/Domain/`, `Puffley/Models/` and `Puffley/Storage/` **do not exist**. The Phase 1 definition listed the pure taper domain as an addition, but the Phase 1 agents were briefed on design system, mascot and gallery only, so it was never built.

**Agent B therefore builds the taper domain from scratch in Phase 2**, on top of its own onboarding scope. Persistence is scoped to the onboarding slice only — `UserProfile` and `TaperPlan`. The full seven-entity store lands with the features that need it.

---

## Conventions

- Swift 6 language mode. `@Observable` (Observation, iOS 17+) for state.
- `Palette` / `Typo` / `Space` / `Radius` from Phase 1 are the only styling source. No new colour or type tokens.
- No `import SwiftData` outside `Puffley/Features/Onboarding/Persistence/`.
- `Puffley/Domain/**` must import neither SwiftData nor SwiftUI.

---

## Agent B — Domain, state, persistence

### B1. Taper domain — `Puffley/Domain/Taper/`

```swift
public enum TaperPace: String, CaseIterable, Sendable {
    case gentle, steady, faster

    public var weeklyReductionRate: Double   // 0.05 / 0.10 / 0.15
    public var displayName: String           // "Gentle" / "Steady" / "Faster"
    public var shortDescription: String      // one line, shown under the name in OptionRow
    public static let standard: TaperPace    // .steady — preselected
}

public struct TaperPlan: Equatable, Sendable {
    public let anchorValue: Double           // continuous domain, never a rendered integer
    public let anchorDate: Date              // the ONBOARDING DAY itself
    public let weeklyReductionRate: Double
    public let floorTarget: Int              // 1

    public init(anchorValue: Double, anchorDate: Date, weeklyReductionRate: Double, floorTarget: Int)
}

public enum TaperCurve {
    /// max(floorTarget, roundHalfUp(anchorValue * pow(1 - r, daysSinceAnchor / 7)))
    /// daysSinceAnchor clamped at max(0, …) as a defensive assertion.
    public static func curveTarget(on date: Date, plan: TaperPlan, calendar: Calendar = .current) -> Int

    /// round(baseline * pow(1 - r, 4)) — the ONLY forward-looking number the app shows.
    public static func fourWeekPreview(baseline: Int, pace: TaperPace) -> Int
}
```

**Binding rules — these are settled and must not be reinterpreted:**
- `anchorDate` is the onboarding day, so `curveTarget(onboardingDay) == baseline` **by construction**.
- Day 0 target equals the entered baseline exactly.
- No reflection or confirmation path may mutate `anchorValue`/`anchorDate` (Option A). Phase 2 writes the anchor exactly once, at onboarding completion.
- Historical targets never change retroactively.
- Preset rates are parameters on `TaperPace`, never hardwired literals in UI code.

### B2. Validation — `Puffley/Features/Onboarding/Models/`

```swift
public enum BaselineValidation: Equatable, Sendable {
    case empty
    case belowMinimum
    case aboveMaximum
    case valid(Int)

    public var isValid: Bool
    public var message: String?      // nil when valid or empty; inline error text otherwise
}

public enum BaselineRules {
    public static let range: ClosedRange<Int>            // 1...500
    public static func validate(_ raw: String) -> BaselineValidation
    public static func clamp(_ value: Int) -> Int
}

public enum EstimateHelper {
    public static let timesPerDayRange: ClosedRange<Int>   // 1...50
    public static let puffsPerTimeRange: ClosedRange<Int>  // 1...50
    /// Clamped into BaselineRules.range. 50 x 50 must NOT yield 2500.
    public static func product(timesPerDay: Int, puffsPerTime: Int) -> Int
}
```

### B3. Flow state — `Puffley/Features/Onboarding/State/`

```swift
public enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome, privacy, baseline, pace, completion

    public var progressIndex: Int?             // nil, 1, 2, 3, nil
    public static let progressTotal: Int       // 3
    public var showsProgressBar: Bool
}

@MainActor
@Observable
public final class OnboardingState {
    public init(store: OnboardingStore)

    public private(set) var step: OnboardingStep
    public var baselineText: String
    public var pace: TaperPace
    public var isEstimateHelperExpanded: Bool
    public var estimateTimesPerDay: Int
    public var estimatePuffsPerTime: Int

    public var baselineValidation: BaselineValidation { get }
    public var canAdvance: Bool { get }        // false only when the CURRENT step blocks
    public var canGoBack: Bool { get }         // false on .welcome and .completion
    public var fourWeekPreview: Int { get }    // uses current baseline + pace
    public private(set) var isComplete: Bool

    public func applyEstimateHelper()          // writes product into baselineText
    public func advance()
    public func goBack()
    public func complete() throws              // persists plan; sets isComplete

    /// Preview/test factory — no persistence, no store required.
    public static func preview(step: OnboardingStep = .welcome,
                               baseline: String = "60",
                               pace: TaperPace = .standard) -> OnboardingState
}
```

`preview(...)` is the affordance that lets Agent A build and preview every screen before Agent B's persistence exists. **Agent B must implement it first.**

### B4. Persistence — `Puffley/Features/Onboarding/Persistence/`

```swift
public protocol OnboardingStore: Sendable {
    func loadPlan() throws -> TaperPlan?
    func save(plan: TaperPlan, baseline: Int, pace: TaperPace) throws
    func loadIsComplete() throws -> Bool
    func markComplete() throws
}

public final class InMemoryOnboardingStore: OnboardingStore {
    public init()
}

public final class SwiftDataOnboardingStore: OnboardingStore {
    public init(container: ModelContainer)
    public static func makeDefaultContainer() throws -> ModelContainer
}
```

Restore-on-relaunch: an incomplete onboarding restarts at `.welcome` with no partial state persisted. Only a **completed** onboarding writes a plan. `@Model` relationships optional with defaults; no unique constraints.

---

## Agent A — Onboarding UI

### A1. Flow root — `Puffley/Features/Onboarding/Views/`

```swift
public struct OnboardingFlowView: View {
    public init(state: OnboardingState)
}
```

The orchestrator wires this into `PuffleyApp`. Agent A owns navigation between steps; **navigation reads and drives `OnboardingState` only** — it holds no duplicate step state of its own.

### A2. Screens — `Puffley/Features/Onboarding/Views/`

Each is `internal` (not `public`) and takes the state:

```swift
struct WelcomeStepView: View     { init(state: OnboardingState) }
struct PrivacyStepView: View     { init(state: OnboardingState) }
struct BaselineStepView: View    { init(state: OnboardingState) }
struct PaceStepView: View        { init(state: OnboardingState) }
struct CompletionStepView: View  { init(state: OnboardingState) }
```

Content per `docs/ui-spec.md` §8.1–8.3. Privacy must display verbatim: **"Your data stays on your device unless you choose to export it."**

Mascot: `neutral` on Welcome, Privacy and Baseline; `settled` on Completion. Pace shows no mascot (it competes with the preview card).

### A3. Shared onboarding components — `Puffley/Features/Onboarding/Components/`

```swift
struct OnboardingScaffold<Content: View>: View {
    init(state: OnboardingState, @ViewBuilder content: () -> Content)
}
```

Owns the common chrome: progress bar (via Phase 1 `OnboardingProgressBar`), back chevron, bottom-anchored CTA, 20pt margins, `Palette.canvas`, keyboard-safe inset.

Agent A may add further components under `Components/` as needed.

### A4. Required states

Every screen must handle: valid, invalid-with-inline-message, disabled CTA, keyboard visible, Dynamic Type to XXL, and widths from **320pt** (iPhone SE) to 440pt. Nothing may clip horizontally — the Phase 1 overflow defect must not recur.

---

## File ownership (authoritative)

| Path | Owner |
|---|---|
| `Puffley/Domain/Taper/**` | B |
| `Puffley/Features/Onboarding/Models/**` | B |
| `Puffley/Features/Onboarding/State/**` | B |
| `Puffley/Features/Onboarding/Persistence/**` | B |
| `Puffley/Features/Onboarding/Views/**` | A |
| `Puffley/Features/Onboarding/Components/**` | A |
| `PuffleyTests/Onboarding/**` | C |
| `Puffley/PuffleyApp.swift` | orchestrator |
| `Puffley/DesignSystem/**` | frozen — read-only for all agents |
| `Puffley.xcodeproj/**` | orchestrator (agents never need it — file-system synchronized groups) |

Agent B may add unit tests for its own domain logic under `PuffleyTests/Onboarding/Domain/**` during Phase 2; Agent C owns everything else under `PuffleyTests/Onboarding/**`.

---

## Integration gate

1. `xcodebuild build` succeeds.
2. `xcodebuild test` succeeds.
3. `grep -rn "import SwiftData" Puffley/Domain Puffley/Features/Onboarding/Views Puffley/Features/Onboarding/Components` → zero hits.
4. `grep -rn "0.05\|0.10\|0.15" Puffley/Features/Onboarding/Views` → zero hits (rates come from `TaperPace`).
5. Each agent's diff touches only its owned paths.
6. `project.pbxproj` byte-identical across all branches.
