# Phase: System-wide Logging & Behavioural Feedback — API Contract (frozen)

App-target-first scope (per orchestrator/user decision). **Deferred to a follow-up Widget-Extension phase:** Live Activity UI and Control Center / Lock Screen Controls (both require a new Widget Extension target; Controls also require the iOS 18 bump we make now). Everything below is deliverable in the **app target** and keeps `main` buildable at every step.

Deployment target raised **17.0 → 18.0** (orchestrator; readies future Controls; no API in the app needs 18 today).

Fully on-device. No AI/accounts/network/payments/social/gamification/streaks.

## 0. Priority / cut order (unchanged from brief)
Build order: Log-puff intent → App Shortcut → Action Button wiring → start/end session + report-craving + start-delay intents → session domain → session UI → cravings-delayed metric → adjust-baseline. **Never cut the Log-Puff intent.** Cut in reverse (adjust-baseline first). Live Activity + Controls already deferred.

## 1. Session counting model (DOCUMENTED before implementation)

**Single source of truth = `PuffEntry`.** A session never contributes a separate count. Concretely:

- `PuffEntry` gains an **optional** `sessionId: UUID?` (nil = standalone; CloudKit-safe: optional + defaulted). Standalone logging is unchanged and remains fully supported; sessions are never required.
- `VapeSession` is **grouping metadata only**: `id, startedAt, endedAt?, source (.app/.intent/.control), isEstimated (provenance), note?` (note only surfaced if a trigger field already exists — it does not, so `note` stays nil/unused this phase).
- Puffs logged while a session is active are ordinary `PuffEntry` records **stamped with that `sessionId`** (each keeps its own timestamp — so a session spanning midnight naturally counts each puff on its real calendar day; no aggregate to split).
- A session's displayed count = **sum of `count` over its `PuffEntry`s** (query by `sessionId`). Marked estimated (`~`) iff any of those entries is an estimate.
- **Ending a session:** user confirms or edits an estimated total. If the edited total **exceeds** the already-logged session puffs, the **positive delta is written as ONE estimated `PuffEntry`** (`sessionId` set, `isEstimate = true`, `timestamp = endedAt`). If equal, nothing extra is written. The total is never allowed below what's already logged. **No double-counting** — Progress/Today count `PuffEntry` records once, and session puffs *are* those records.
- **Recovery:** on resolve/launch, any session with `endedAt == nil` and `startedAt < startOfToday` is **lazily auto-closed** (`endedAt = 23:59:59` of its start day, `source` unchanged, no estimate delta added) — mirrors the taper plan's lazy-close rule. **Ending an already-ended session is a no-op (idempotent).** At most one active (open) session at a time; starting a second while one is open is prevented in the service.

## 2. Cravings-delayed-this-week metric (DEFINED before implementation)

Pure, derived from existing `Craving` records (no new storage, no fabricated outcomes):

- Window = `[calendar.startOfWeek(for: now), now]` — injectable `Calendar` (weekday boundary from the calendar).
- **`cravingsDelayed`** = count of `Craving` where `timestamp ∈ window` **and** `outcome == .resisted` ("passed"). Every craving already starts a delay (has `startedAt`+`delayMinutes`), so "a delay started" is implicit.
- **`minutesOfSpace`** = sum over those resisted cravings of the elapsed delay: `min(endedAt − startedAt, delayMinutes·60)` when `endedAt` present, else `delayMinutes·60`, in whole minutes.
- **Not success:** `outcome == nil` (abandoned/unknown) and `outcome == .gaveIn` are **excluded** from `cravingsDelayed`. "I vaped" (`gaveIn`) remains equally present in the raw data and is **never framed as failure** anywhere.
- Copy (Agent A): "N cravings passed after a delay this week" / "You created M minutes of space this week". Empty (0) → a calm neutral line, never punitive. Sparse handled.
- Accessibility description provided. **Export:** the export stays a raw-records snapshot; this metric is *derived on read*, not stored — so it is **not** added to `ExportBundle` (the raw craving `outcome`s that feed it are already exported). Documented, not a gap.

## 3. Frozen shared types & APIs

Orchestrator commits a compiling **skeleton** of the types Agent A consumes; Agent B fills the real bodies.

### Domain / stores (Agent B)
```swift
// Puffley/Features/Tracking/Models/PuffEntry.swift  (B edits: add field, keep memberwise init additive)
public struct PuffEntry { public let id, timestamp, count, isEstimate; public let sessionId: UUID?  // default nil }

// Puffley/Features/Session/Models/VapeSession.swift  (B)
public struct VapeSession: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let startedAt: Date
    public var endedAt: Date?
    public let source: SessionSource          // .app | .intent | .control
    public var isEstimated: Bool
}
public enum SessionSource: String, Codable, Sendable { case app, intent, control }

// Puffley/Features/Session/Persistence/VapeSessionStore.swift  (B) — own SwiftData file
public protocol VapeSessionStore: Sendable {
    func activeSession() throws -> VapeSession?         // endedAt == nil
    func append(_ session: VapeSession) throws
    func update(_ session: VapeSession) throws          // by id; idempotent end
    func all() throws -> [VapeSession]
}
// + InMemoryVapeSessionStore, SwiftDataVapeSessionStore (Sessions.store)

// PuffStore gains (B): entries(inSession:) or reuse allEntries()+filter — B adds:
//   func entries(inSession id: UUID) throws -> [PuffEntry]
```

### Shared action services (Agent B) — the ONE place actions happen; reused by app + intents
```swift
// Puffley/Actions/*  (B) — pure services; each opens the shared default container(s) and performs the op.
public struct PuffLoggingService: Sendable {          // reuses PuffStore only; NO taper logic
    public init(puffStore: PuffStore, sessionStore: VapeSessionStore, clock: @Sendable () -> Date = Date.init)
    public func logSingle() throws -> Int              // +1 exact, stamped with active session if any; returns new today-count
    public func logBatch() throws -> Int               // +5 estimate
    public func logRetroactive(count: Int, at: Date) throws
}
public struct SessionService: Sendable {
    public init(sessionStore: VapeSessionStore, puffStore: PuffStore, clock: ...)
    public func start(source: SessionSource) throws -> VapeSession   // no-op-safe if one already active (returns it)
    public func end(estimatedTotal: Int?) throws -> VapeSession      // idempotent; writes delta estimate entry
    public func recoverStaleSessions(calendar: Calendar) throws      // lazy midnight auto-close
}
public struct CravingActionService: Sendable {
    public init(cravingStore: CravingStore, clock: ...)
    public func startDelay(minutes: Int) throws -> Craving           // creates the craving+delay
    public func record(_ id: UUID, outcome: CravingOutcome) throws   // idempotent by id
}
// Factory (orchestrator-owned, used by intents to build services from the real default containers):
enum ActionServices { static func make() throws -> (PuffLoggingService, SessionService, CravingActionService) }
```

### App Intents + Shortcuts (Agent B) — `Puffley/Intents/**`
`LogPuffIntent`, `LogFivePuffsIntent`, `LogRetroactivePuffIntent`, `StartSessionIntent`, `EndSessionIntent`, `ReportCravingIntent`, `StartCravingDelayIntent`. Each `perform()` builds services via `ActionServices.make()`, does the op, returns `.result(dialog:)` confirmation. **Not** `openAppWhenRun` for the log/session/craving-start actions (they run in the background process while the app is closed). Failures **throw** (surfaced by the system) — never silently swallow. `AppShortcutsProvider` with the suggested phrases (only claim what App Intents phrase-matching actually supports).

### Progress metric (B derivation, A presentation)
```swift
// Puffley/Features/Progress/Analytics/CravingMetrics.swift (B, pure)
public struct CravingWeekMetrics: Equatable, Sendable { public let cravingsDelayed: Int; public let minutesOfSpace: Int }
public enum CravingMetrics { public static func thisWeek(cravings: [Craving], now: Date, calendar: Calendar) -> CravingWeekMetrics }
// ProgressReport gains (B): public let cravingWeek: CravingWeekMetrics
// ProgressState gains (B): a cravingStore dependency + exposes report.cravingWeek
```

### Adjust baseline (B domain, A UI)
```swift
// Puffley/Features/Onboarding/Domain/AdjustBaseline.swift (B, pure)
public enum AdjustBaseline {
    // New plan: anchorValue = Double(newBaseline), anchorDate = startOfDay(tomorrow), rate/floor preserved.
    // Changes NO already-rendered target for any day <= today (future-only). Persisted via OnboardingStore.updatePlan.
    public static func revisedPlan(current: TaperPlan, newBaseline: Int, now: Date, calendar: Calendar) -> TaperPlan
    // Before/after preview values for the UI (today's target vs first new target).
    public static func preview(current: TaperPlan, newBaseline: Int, now: Date, calendar: Calendar) -> (todayTarget: Int, tomorrowNewTarget: Int)
}
```

## 4. Ownership map (non-overlapping, by LAYER — file-level disjoint)

| Owner | Files |
|---|---|
| **Agent A — System/feature UI** | `Puffley/Features/Session/Views/**` (start/active/end/confirm UI), `Puffley/Features/Settings/AdjustBaselineView.swift` (new), `Puffley/Features/Progress/Components/CravingsDelayedCard.swift` (new) + edits to `Progress/Views/ProgressView.swift` to place it, intent-confirmation copy, empty states for the above. **No persistence/analytics.** Reuses v2 DesignSystem + `Motion`. Preserve invariants (no red/orange; non-punitive; no mascot on Today). |
| **Agent B — Intents/domain/analytics** | `Puffley/Intents/**`, `Puffley/Actions/**`, `Puffley/Features/Session/{Models,Persistence,State}/**`, `PuffEntry.swift`+`PuffStore.swift`+`SwiftDataPuffStore.swift` (add `sessionId`), `Puffley/Features/Progress/Analytics/CravingMetrics.swift` + `Progress/Models/ProgressReport.swift` + `Progress/State/ProgressState.swift` (add metric + craving dep), `Puffley/Features/Onboarding/Domain/AdjustBaseline.swift`. **No feature views.** |
| **Orchestrator** | iOS 18 bump + `INFOPLIST_KEY_NSSupportsLiveActivities`/App-Shortcuts registration in `project.pbxproj`; `PuffleyApp.swift` routing + DI (construct `VapeSessionStore`, wire `ProgressState` craving dep, expose session UI entry, `AdjustBaselineView` in Settings); `ActionServices.make()` factory over real default containers; the frozen skeleton; integration; conflict resolution; verification. |
| **Agent C** (after A+B integrate & build) | `PuffleyTests/**` + validation: all intents, rapid repeat logging, intent-while-closed (best-effort in sim), Action Button shortcut path, session start/end + no-double-count + midnight + stale recovery + idempotent end, craving metric derivation (window/exclusions/empty/sparse), baseline adjustment preserves history, Release build, accessibility, Reduce Motion, screenshots. Not solely unit tests. |

## 5. Idempotency / safety rules (all agents)
- Log actions: each deliberate invocation appends exactly one entry (rapid repeats all count). The system does not retry a *successful* `perform()`; a *failed* perform throws (surfaced), never silently dropped.
- `SessionService.end` and `CravingActionService.record` are **idempotent by id** (ending/recording twice is a no-op after the first).
- Starting a session while one is active returns the existing one (no second active session).
- Every action goes through the shared services — no duplicated persistence or taper logic anywhere.

## 6. Acceptance / demo
Debug + Release green; full existing suite + new tests pass. Demo path (app-target portion): Action Button → `LogPuffIntent` logs one puff in the background → confirmation dialog → open Puffley → Today + Progress already updated → Progress shows "N cravings passed after a delay this week". (Live-Activity/Lock-Screen craving-delay portion is the deferred follow-up.) Do not auto-clean worktrees. Stop after the final report.
