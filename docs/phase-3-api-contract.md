# Phase 3 — Frozen Public API Contract (Today / Core Tracking)

**Status:** FROZEN. Agreed before agent launch.
**Purpose:** Agent A builds the Today UI against state Agent B has not written yet. This is the interface they meet at. If an implementation disagrees with this file, the implementation is wrong.
**Change control:** orchestrator only.

Values from `docs/ui-spec.md` §8.4 and the plan's "Puff & Session Tracking" acceptance criteria + Phase 3 block.

---

## Scope decisions (recorded)

Phase 3 ships the **Today screen** and core puff logging only.

- **Double-tap handling: undo-based.** Two rapid taps ALWAYS register two puffs (settled, ui-spec §5). Accidental doubles are reversed by the undo affordance. **No debounce, no dropped taps.**
- **Logging controls: `+1`, `+5`, and retroactive entry** ("Add earlier today").
- **Five states:** empty, normal, near-limit, at-limit, over-limit.
- **Sessions are NOT in this phase** (deferred to a later step, per the plan). No session UI, no session model.
- **No mascot on Today** — ui-spec §7 forbids the mascot near a consumption number. Any mascot on Today is a defect.

Excluded (do not build): craving, reflection, progress charts, sessions, export, widgets, shortcuts, AI, payments, accounts, networking, social.

---

## Architecture

The Today screen depends on two things:
1. The **TaperPlan** — already persisted by onboarding. The orchestrator reads it via `OnboardingStore.loadPlan()` at routing time and injects it. Agent B does NOT re-read onboarding storage.
2. **Puff entries** — new, owned by Agent B (`PuffStore`), in their own SwiftData container/file, independent of the onboarding container.

Targets are computed from the injected plan via the existing `TaperCurve.curveTarget(on:plan:calendar:)` — Agent B reads it, never mutates the plan (Option A, settled).

---

## Conventions

- Swift 6. `@Observable` (Observation) for state. `@MainActor` where the type touches UI.
- `Palette` / `Typo` / `Space` / `Radius` from Phase 1 are the only styling source. No new tokens.
- `import SwiftData` confined to `Puffley/Features/Tracking/Persistence/`.
- Clock and Calendar are **injectable** everywhere a date decision is made — no bare `Date()` in domain logic.

---

## Agent B — Domain, state, persistence

### B1. Puff entry — `Puffley/Features/Tracking/Models/`

```swift
public struct PuffEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let count: Int          // +1 -> 1, +5 -> 5, retroactive -> user value
    public let isEstimate: Bool    // +1 -> false, +5 -> true, retroactive -> true

    public init(id: UUID = UUID(), timestamp: Date, count: Int, isEstimate: Bool)
}
```

### B2. Derived status — `Puffley/Features/Tracking/Models/`

```swift
public enum TodayStatus: Equatable, Sendable {
    case empty       // no entries today (count == 0)
    case normal      // 0 < count, below the near-limit threshold
    case nearLimit   // count >= 80% of target, but < target
    case atLimit     // count == target
    case overLimit   // count > target
}
```

**Near-limit threshold is integer, not float:** `nearLimit` begins when `5 * count >= 4 * target` (i.e. ≥80%) and `count < target`. Plan test: fires at 80, not at 79.

```swift
public struct TodaySnapshot: Equatable, Sendable {
    public let count: Int              // sum of today's entry counts
    public let target: Int             // curveTarget(today)
    public let remaining: Int          // target - count (SIGNED; negative when over). Agent A clamps for display.
    public let status: TodayStatus
    public let nextTarget: Int         // curveTarget(tomorrow) — the "next planned target"
    public let containsEstimates: Bool // true iff >=1 of today's entries isEstimate
    public let canUndo: Bool           // an in-session most-recent entry exists to undo
}
```

### B3. Store — `Puffley/Features/Tracking/Persistence/`

```swift
public protocol PuffStore: Sendable {
    func entries(onDayOf date: Date, calendar: Calendar) throws -> [PuffEntry]
    func append(_ entry: PuffEntry) throws
    func remove(id: UUID) throws
    func allEntries() throws -> [PuffEntry]   // for tests/relaunch verification
}

public final class InMemoryPuffStore: PuffStore { public init() }

public final class SwiftDataPuffStore: PuffStore {
    public init(container: ModelContainer)
    public static func makeDefaultContainer() throws -> ModelContainer
}
```

- `@Model PuffEntryModel` — all fields with defaults, no `@Attribute(.unique)`, no relationships (CloudKit-safe, Risk 6).
- **Unlogged days are never stored as zero.** Absence of entries for a day means no rows for that day — there is no zero-count row. A day with no entries yields `count == 0, status == .empty`, which is a distinct claim from a logged zero.
- Grouping is by `calendar.startOfDay(timestamp)`.

### B4. State — `Puffley/Features/Tracking/State/`

```swift
@MainActor
@Observable
public final class TodayState {
    public init(store: PuffStore,
                plan: TaperPlan,
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current)

    public private(set) var snapshot: TodaySnapshot

    // Logging — each call ALWAYS creates an entry. No debounce.
    public func logSingle()                                   // count 1, isEstimate false
    public func logBatch()                                    // count 5, isEstimate true
    public func addRetroactive(count: Int, at timestamp: Date) // isEstimate true; timestamp clamped to [startOfToday, now]

    // Undo — removes the most recent entry logged THIS session.
    public func undo()          // no-op if canUndo == false
    public func clearUndo()     // drops the undo pointer without removing the entry (used by A's 5s auto-dismiss)

    public func refresh()       // recompute snapshot (call on foreground / date-boundary)

    /// Preview/test factory — no persistence required. Agent A depends on this
    /// to render every state without a store.
    public static func preview(status: TodayStatus,
                               count: Int? = nil,
                               target: Int = 20,
                               canUndo: Bool = false) -> TodayState
}
```

Behaviour that is settled and testable:
- `logSingle`/`logBatch` append an entry dated `clock()` and set the undo pointer to it; `canUndo` becomes true.
- `undo` removes the entry the pointer references and clears the pointer; `canUndo` returns to false. Undo only ever removes the in-session most-recent entry, never earlier history.
- `clearUndo` clears the pointer only (the 5-second window expiring in the UI) — the entry stays.
- On relaunch, `canUndo == false` until something is logged this session.
- `remaining` is signed; `nextTarget` is `curveTarget(tomorrow)`.
- Date-boundary: `snapshot` reflects entries whose `startOfDay(timestamp) == startOfDay(clock())`. `refresh()` re-evaluates against the current `clock()`, so crossing midnight then refreshing yields the new day's count.
- `curveTarget(today) == baseline` on day 0 (inherited, do not reinterpret).

---

## Agent A — Today UI

### A1. Screen root — `Puffley/Features/Today/Views/`

```swift
public struct TodayView: View {
    public init(state: TodayState)
}
```

Layout per ui-spec §8.4:
- Greeting (`subhead`, `inkSecondary`).
- Hero block: `heroNumeral` count, `title2` "of N today" beneath. **No ring, gauge, or arc.** If `containsEstimates`, count shows the `~` prefix (via `EstimateBadge` treatment).
- Remaining-allowance line and next-target line, calm copy.
- Side-by-side log buttons: `+1` (`LogButton .increment`, 72pt) and `+5` (`LogButton .batch`, 72pt), `Space.s4` gap.
- Tertiary "Add earlier today" → retroactive sheet.
- Undo affordance: appears after a log, auto-dismisses after **5 seconds** (A owns this timer; call `state.clearUndo()` on expiry, `state.undo()` on tap).
- **Over-limit:** count colour shifts to `Palette.outcomeOver` + one `footnote` line "Above today's number." **No banner, no icon, no mascot, no red, no background change.**

### A2. Five states
Render all five (`empty`, `normal`, `nearLimit`, `atLimit`, `overLimit`) via `TodayState.preview(status:)`, each with a `#Preview`. No punitive colour, no shame copy, no mascot anywhere on Today.

### A3. Constraints
- 320pt → 440pt width, no horizontal clipping.
- Dynamic Type to XXL.
- The bottom controls must stay visible without scrolling on iPhone SE — reuse the pinned-CTA lesson from Phase 2 (do not put the primary controls inside an unpinned scroll region).
- Retroactive sheet: number pad must not hide its confirm control (keyboard-safe).

### A4. Components — `Puffley/Features/Today/Components/`
Agent A may add components here (e.g. the hero block, undo pill, retroactive sheet). Retroactive input reuses `BaselineRules`-style clamping only if trivially available; otherwise A validates count ≥ 1 locally and B clamps the timestamp.

---

## File ownership (authoritative)

| Path | Owner |
|---|---|
| `Puffley/Features/Tracking/Models/**` | B |
| `Puffley/Features/Tracking/State/**` | B |
| `Puffley/Features/Tracking/Persistence/**` | B |
| `Puffley/Features/Tracking/Services/**` | B |
| `Puffley/Features/Today/Views/**` | A |
| `Puffley/Features/Today/Components/**` | A |
| `PuffleyTests/Today/**`, `PuffleyTests/Tracking/**` | C |
| `Puffley/PuffleyApp.swift` | orchestrator |
| `Puffley/DesignSystem/**`, `Puffley/Domain/**`, `Puffley/Features/Onboarding/**` | frozen — read-only |

Agent B may add its own domain tests under `PuffleyTests/Tracking/Domain/**`; Agent C owns the rest of `PuffleyTests/Today/**` and `PuffleyTests/Tracking/**`.

Note the split: Agent B's tracking logic lives under `Features/Tracking/`, Agent A's screen under `Features/Today/`. They share no directory.

---

## Integration gate

1. `xcodebuild build` succeeds.
2. `xcodebuild test` succeeds (all prior tests still green).
3. `grep -rn "import SwiftData" Puffley/Features/Today Puffley/Features/Tracking/Models Puffley/Features/Tracking/State` → zero hits.
4. `grep -rn "PuffleyMascot" Puffley/Features/Today` → **zero hits** (no mascot on Today).
5. `grep -rn "0.05\|0.10\|0.15" Puffley/Features/Today Puffley/Features/Tracking` → zero hits.
6. Each agent's diff touches only its owned paths.
7. `project.pbxproj` byte-identical across all branches.
