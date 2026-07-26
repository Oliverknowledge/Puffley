# Phase 6 — Frozen Public API Contract (Craving Capture & Delay Intervention)

**Status:** FROZEN. Agreed before agent launch.
**Purpose:** Agent A builds the craving flow UI against state Agent B has not written yet. If an implementation disagrees with this file, the implementation is wrong.
**Change control:** orchestrator only.

Sources: plan §Craving criteria + Step 6, R-5 (delay timer), ui-spec §8.7, §7 (mascot rules).

---

## Scope decisions (recorded)

Phase 6 = **the Craving → Delay → Outcome flow**, self-contained. IN:
- "I'm having a craving" entry from Today → duration picker → wall-clock delay timer → outcome prompt.
- Presets `{2, 5, 10, 15}` min; first-run default 5; thereafter **last-used, persisted across relaunch**.
- Wall-clock timer (recomputes from `startedAt`; backgrounding the full duration still completes it).
- Local completion notification, permission requested lazily at first timer start, **timer works fully if denied**.
- Outcome persistence: `resisted` / `gaveIn`; dismissed-without-answering → `outcome == nil`.
- Ending early routes to the outcome prompt and is **not** recorded as `gaveIn`.

OUT (deferred): the "cravings delayed this week" **Progress metric** (that retrofit into the frozen Progress screen is a separate follow-up, not Step 6). Also: AI, widgets, shortcuts, payments, accounts, networking, social, sessions.

---

## Load-bearing rules (settled — do not reinterpret)

1. **The gave-in path is non-punitive.** "I vaped" is the same size as "It passed", no red/orange, no ✗/⚠ glyph, no mascot, no message, no follow-up — it silently records and dismisses. No copy containing "fail", "relapse", "lost", "broke", "streak". This is the single most important rule.
2. **Wall-clock timer.** Remaining time is a pure function of `(startedAt, minutes, now)` — never accumulated ticks. Backgrounding for the full duration completes it; foreground return recomputes.
3. **Ending early ≠ gaving in.** "I'm done waiting" routes to the outcome prompt; it does not itself record `gaveIn`.
4. **Dismiss-without-outcome** persists `outcome == nil` and is excluded from any "cravings delayed" count.
5. **Notification denial is graceful.** The timer and outcome flow work completely without notification permission.
6. **Mascot: `attentive` (breathing) ONLY on the timer screen.** Never on the outcome prompt, never in the gave-in path (rule 1), never reacting to which outcome was chosen (ui-spec §7).
7. Last-used duration persists across relaunch.

---

## Agent B — Domain, timer, persistence, notifications — `Puffley/Features/Craving/{Models,State,Persistence,Services}/`

### B1. Models — `Models/`

```swift
public enum DelayDuration: Int, CaseIterable, Sendable, Codable {
    case two = 2, five = 5, ten = 10, fifteen = 15
    public var minutes: Int { rawValue }
    public static let standard: DelayDuration = .five   // first-run default
}

public enum CravingOutcome: String, Codable, Sendable { case resisted, gaveIn }

public struct Craving: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date        // when logged
    public let delayMinutes: Int
    public let startedAt: Date        // timer start
    public var endedAt: Date?         // completion or early end
    public var outcome: CravingOutcome?   // nil = dismissed without answering
    public init(id: UUID = UUID(), timestamp: Date, delayMinutes: Int,
                startedAt: Date, endedAt: Date? = nil, outcome: CravingOutcome? = nil)
}

/// Pure wall-clock timer (rule 2). No stored ticks, no captured Date().
public enum DelayTimer {
    public static func remaining(startedAt: Date, minutes: Int, now: Date) -> TimeInterval  // clamped >= 0
    public static func isComplete(startedAt: Date, minutes: Int, now: Date) -> Bool
}
```

### B2. Persistence — `Persistence/`

```swift
public protocol CravingStore: Sendable {
    func append(_ craving: Craving) throws
    func update(_ craving: Craving) throws       // by id
    func all() throws -> [Craving]
    func lastUsedDuration() throws -> DelayDuration?
    func setLastUsedDuration(_ duration: DelayDuration) throws
}
public final class InMemoryCravingStore: CravingStore { public init() }
public final class SwiftDataCravingStore: CravingStore {
    public init(container: ModelContainer)
    public static func makeDefaultContainer() throws -> ModelContainer
}
```

`@Model CravingModel` (+ a tiny persisted last-used-duration record) — all fields defaulted, no unique constraints, no relationships. Own container. `import SwiftData` confined to `Persistence/`.

### B3. Notifications — `Services/`

```swift
public protocol DelayNotificationScheduling: Sendable {
    func requestAuthorizationIfNeeded() async
    func scheduleCompletion(cravingID: UUID, at fireDate: Date) async
    func cancel(cravingID: UUID) async
}
public final class UserNotificationScheduler: DelayNotificationScheduling {   // UNUserNotificationCenter-backed
    public init()
}
public final class NoopNotificationScheduler: DelayNotificationScheduling {   // previews/tests
    public init()
}
```

Denial-safe: `requestAuthorizationIfNeeded` never blocks the flow; scheduling is best-effort.

### B4. State — `State/`

```swift
@MainActor @Observable
public final class CravingState {
    public enum Phase: Equatable, Sendable { case pickDuration, timing, outcome }

    public init(store: CravingStore,
                notifications: DelayNotificationScheduling,
                clock: @escaping () -> Date = Date.init)

    public private(set) var phase: Phase          // starts .pickDuration
    public var selectedDuration: DelayDuration    // prefilled from lastUsed ?? .standard
    public private(set) var remaining: TimeInterval  // wall-clock, updated by tick()
    public private(set) var isComplete: Bool

    public func start()                    // persist craving, request notif, schedule completion, phase → timing
    public func tick()                     // recompute remaining/isComplete from clock(); when complete, phase → outcome
    public func endEarly()                 // set endedAt, cancel notif, phase → outcome (NOT gaveIn)
    public func record(_ outcome: CravingOutcome)  // persist outcome + endedAt; done
    public func dismissWithoutOutcome()    // leave outcome nil; done
    public private(set) var isFinished: Bool  // true once record/dismiss called — the flow can close

    public static func preview(_ phase: Phase, remaining: TimeInterval = 240) -> CravingState
}
```

`start()` persists `setLastUsedDuration(selectedDuration)`. `record`/`dismissWithoutOutcome` set `isFinished`. The flow view observes `isFinished` to dismiss.

---

## Agent A — Craving UI — `Puffley/Features/Craving/{Views,Components}/`

```swift
public struct CravingFlowView: View { public init(state: CravingState) }
```

Switches on `state.phase` (ui-spec §8.7):
- **pickDuration**: four capsule chips (2/5/10/15 min) bound to `state.selectedDuration` (prefilled). Primary "Start" → `state.start()`. Calm; `accent`/`accentTint` channel.
- **timing**: takes over the screen, `accentTint` background. Large ring (`radiusFull`, 4pt `accent`) with remaining time in `heroNumeral` **monospaced** (`DelayTimer`-derived via `state.remaining`; drive `state.tick()` on a timer). Mascot `.attentive` below with the slow breathing loop (~4s) — the ONLY animation. One `callout` line of steady copy. Secondary "I'm done waiting" → `state.endEarly()` — never styled as failure/escape.
- **outcome**: "Did the craving pass?" Two **equal-weight** buttons: "It passed" (`PrimaryButton`) → `state.record(.resisted)`; "I vaped" (`SecondaryButton`, identical size, no red, no shrinking) → `state.record(.gaveIn)`. **The gave-in path shows no mascot, no message, no follow-up** (rule 1). No mascot on this screen at all.

Constraints: no punitive colour/glyph/copy (rule 1); mascot ONLY `.attentive` on the timer, nowhere else (rule 6); no "streak"; no `import SwiftData`; SE-safe (controls reachable without scrolling on 375×667); Dynamic Type XXL; 320–440pt no clip. `#Preview` for each phase.

---

## Orchestrator — entry + wiring

Adds the "I'm having a craving" (`accent`) entry on the Today surface (in the Today container, without editing the frozen `TodayView`), presenting `CravingFlowView` as a `fullScreenCover` that dismisses on `isFinished`. Wires a shared `SwiftDataCravingStore` + the real `UserNotificationScheduler`. Adds a DEBUG `-cravingPhase <pickDuration|timing|outcome>` hook. Preserves onboarding/Today/Reflection/Progress routing and the tab bar.

---

## File ownership

| Path | Owner |
|---|---|
| `Puffley/Features/Craving/{Models,State,Persistence,Services}/**` | B |
| `Puffley/Features/Craving/{Views,Components}/**` | A |
| `PuffleyTests/Craving/**` | C |
| `PuffleyTests/Craving/Domain/**` | B (own domain tests) |
| `Puffley/PuffleyApp.swift`, `Puffley.xcodeproj/**`, `docs/**` | orchestrator |
| everything else | frozen — read-only |

A and B share no directory. No prior-phase file is modified (the Today entry is added in the orchestrator's container, not `TodayView`).

---

## Integration gate

1. Build + all prior tests (251) still pass.
2. `grep -rn "import SwiftData" Puffley/Features/Craving/Views Puffley/Features/Craving/Models Puffley/Features/Craving/State` → zero.
3. Gave-in non-punitive: `grep -rin "fail\|relapse\|\blost\|\bbroke\|streak" Puffley/Features/Craving` → zero; no red/system-red literal in the outcome path.
4. `grep -rn "PuffleyMascot" Puffley/Features/Craving` → hits ONLY in the timing view (never outcome/gave-in).
5. `DelayTimer` is a pure function of its args (no bare `Date()`); backgrounding-full-duration completes it (B test).
6. Ending early does not record `gaveIn`; dismiss-without-outcome leaves `outcome == nil` (B tests).
7. Each agent's diff stays in owned paths; `project.pbxproj` byte-identical across branches.
