# Phase 7 API Contract — Export (frozen)

Derived from the consensus plan **Step 7 — Export** (`.omc/plans/puffley-mvp-consensus-plan.md` §E-ter, R-6) and ui-spec §8.8. Frozen by the orchestrator before agents launch. **Do not reopen settled decisions.**

## 0. Scope & reconciliation with the plan

Phase 7 delivers **user-initiated JSON + CSV export via a share sheet**, reachable from a new **Settings** tab (ui-spec §8.8: bottom tab bar Today · Progress · Settings).

The plan's R-6 export schema was written in iteration 2, before Phases 3/4/6 finalised the entities. The frozen schema below serialises the **actual persisted entities**. Deviations from R-6, with rationale:

- **No `sessions.csv`.** Vape *sessions* were never built (the MVP is standalone-puff only — there is no `VapeSession` model or store). A `sessions.csv` would be a phantom file. Dropped. The `session_id` column on `puffs.csv` is likewise dropped (every puff is standalone).
- **`cravings.csv` columns follow the built `Craving`**, which has no `intensity` and does have `startedAt`/`endedAt` (Phase 6). Columns: `id, timestamp, delay_minutes, started_at, ended_at, outcome`.
- **`profile.csv` replaces the phantom fourth file**, so CSV export is still "four flat files, one per entity" (R-6): profile, puffs, cravings, daily_targets.
- **JSON round-trip scope** is exactly R-6's corrected form: encode → decode → deep-equals the source DTO graph. **No import path is built or claimed.**

Deferred (NOT Phase 7): the other Settings rows in ui-spec §8.8 — Adjust baseline, Delay length, About, Delete all data. Settings this phase contains **only** the Export section + the privacy footnote.

## 1. Ownership map (non-overlapping)

| Owner | Files |
|---|---|
| **Orchestrator** | `docs/phase-7-api-contract.md`; the frozen skeleton committed to `main` (`Puffley/Export/ExportBundle.swift` complete + stub bodies in `ExportService`/`JSONExporter`/`CSVExporter`); `Puffley/PuffleyApp.swift` (`RootRouter.makeExportService()`, `RootTabView` third tab) at integration; integration; simulator review; final report |
| **Agent A — Export domain** | `Puffley/Export/ExportService.swift`, `Puffley/Export/JSONExporter.swift`, `Puffley/Export/CSVExporter.swift` — fills in the real bodies of the skeleton. Pure Swift, no SwiftData, no UIKit/SwiftUI. |
| **Agent B — Settings UI** | `Puffley/Features/Settings/SettingsView.swift`, `Puffley/Features/Settings/ExportSection.swift`, `Puffley/Features/Settings/ShareSheet.swift` — calls the frozen `ExportService` API. |
| **Agent C — Tests** (after A+B integrate & app builds) | `PuffleyTests/Export/ExportRoundTripTests.swift`, `PuffleyTests/Export/CSVExporterTests.swift`, `PuffleyTests/Export/ExportServiceTests.swift`, `PuffleyTests/Export/PurityGateTests.swift`, `PuffleyTests/Settings/SettingsOverflowTests.swift` + validation report |

A edits only `Puffley/Export/`; B adds only `Puffley/Features/Settings/`; they never touch the same file. The orchestrator commits the skeleton to `main` first so both branch from an already-compiling API surface (B needs A's types; this removes the cross-worktree stub-merge hazard).

## 2. Frozen shared types (orchestrator-owned; on `main` before branching)

```swift
// Puffley/Export/ExportBundle.swift — COMPLETE in the skeleton; A does not edit.
public struct ExportBundle: Codable, Equatable, Sendable {
    public struct Profile: Codable, Equatable, Sendable {
        public let anchorValue: Double
        public let anchorDate: Date
        public let weeklyReductionRate: Double
        public let floorTarget: Int
        public let onboardingComplete: Bool
    }
    public struct Puff: Codable, Equatable, Sendable {
        public let id: UUID
        public let timestamp: Date
        public let count: Int
        public let isEstimate: Bool
    }
    public struct Craving: Codable, Equatable, Sendable {
        public let id: UUID
        public let timestamp: Date
        public let delayMinutes: Int
        public let startedAt: Date
        public let endedAt: Date?
        public let outcome: String?   // "resisted" | "gaveIn" | nil
    }
    public struct DailyTarget: Codable, Equatable, Sendable {
        public let date: Date
        public let value: Int
        public let source: String     // DailyTargetSource.rawValue
    }
    public let schemaVersion: Int     // == 1
    public let exportedAt: Date
    public let profile: Profile?      // nil if no completed plan
    public let puffs: [Puff]
    public let cravings: [Craving]
    public let dailyTargets: [DailyTarget]

    public init(schemaVersion: Int = 1, exportedAt: Date, profile: Profile?,
                puffs: [Puff], cravings: [Craving], dailyTargets: [DailyTarget])
}
```

```swift
// Puffley/Export/ExportService.swift — signatures frozen; A fills bodies.
public enum ExportError: Error { case notImplemented }   // removed by A

public struct ExportService: Sendable {
    public init(onboardingStore: OnboardingStore, puffStore: PuffStore,
                targetStore: DailyTargetStore, cravingStore: CravingStore,
                clock: @escaping @Sendable () -> Date = Date.init)

    /// Reads all four stores and assembles the immutable DTO graph.
    public func buildBundle() throws -> ExportBundle

    /// Writes `puffley-export.json` (one ExportBundle) into `directory`; returns its URL.
    public func writeJSON(into directory: URL) throws -> URL

    /// Writes the four CSV files into `directory`; returns their URLs in the
    /// order [profile.csv, puffs.csv, cravings.csv, daily_targets.csv].
    public func writeCSVs(into directory: URL) throws -> [URL]

    /// Convenience for the UI: creates a fresh unique temp directory, writes
    /// the JSON file and the four CSV files into it, and returns all five URLs
    /// (JSON first). Both formats are offered through the same share sheet (R-6).
    public func exportAll() throws -> [URL]
}
```

## 3. Serialisation rules (Agent A)

**JSON** (`JSONExporter`): `JSONEncoder` with `.dateEncodingStrategy = .iso8601`, `.outputFormatting = [.prettyPrinted, .sortedKeys]`. File name `puffley-export.json`. The matching decoder (`.iso8601`) must decode the file back to a bundle that is `==` the source — the round-trip contract. (A may expose `encode(_:) -> Data` / `decode(_:) -> ExportBundle` so the test can round-trip without touching the filesystem.)

**CSV** (`CSVExporter`), RFC-4180: UTF-8, `\r\n` line terminators, a header row per file, every field emitted through one shared quoting routine — a field is wrapped in double quotes iff it contains `,`, `"`, `\r`, or `\n`, and embedded `"` are doubled. Dates are ISO-8601 strings (same format as JSON). Booleans are `true`/`false`. Optionals (`ended_at`, `outcome`) are the empty string when nil.

| File | Header (exact) |
|---|---|
| `profile.csv` | `anchor_value,anchor_date,weekly_reduction_rate,floor_target,onboarding_complete` |
| `puffs.csv` | `id,timestamp,count,is_estimate` |
| `cravings.csv` | `id,timestamp,delay_minutes,started_at,ended_at,outcome` |
| `daily_targets.csv` | `date,value,source` |

`profile.csv` has exactly one data row (or header-only when `profile == nil`). Row order for the list entities is by `timestamp`/`date` ascending, stable.

## 4. Store reads (Agent A)

`buildBundle()` pulls exclusively from the injected pure store protocols — no SwiftData, no `@Model`:
- `profile`: `onboardingStore.loadPlan()` → `TaperPlan?` (→ `Profile` when non-nil) with `onboardingComplete = onboardingStore.loadIsComplete()`.
- `puffs`: `puffStore.allEntries()` → `[PuffEntry]`, sorted by `timestamp`.
- `cravings`: `cravingStore.all()` → `[Craving]`, sorted by `timestamp`; `outcome` mapped via `CravingOutcome.rawValue`.
- `dailyTargets`: `targetStore.records()` → `[DailyTargetRecord]`, sorted by `date`; `source` via `DailyTargetSource.rawValue`.

## 5. Settings UI (Agent B)

`SettingsView(makeExport: @escaping () -> ExportService?)` — a grouped list on `Palette.canvas`, `radiusMD` sections (ui-spec §8.8), using existing DesignSystem components (`BaseCard`/`OptionRow`/buttons, `Typo`, `Palette`, `Space`). One active section (`ExportSection`):
- Title "Export data" (or a single "Export my data" action row).
- Tapping it builds `makeExport()?.exportAll()` (off the main thread is fine; data is tiny) and presents `ShareSheet(items: urls)`. On `nil`/throw, show a calm inline error — never a crash.
- `footnote` line, verbatim: **"Your data stays on your device unless you choose to export it."**
- Must be usable at Dynamic Type accessibility XXL (Phase 7 inherits the Phase-6 accessibility bar): scrollable, no clipped/overlapping controls, no horizontal overflow, ≥44pt tap targets.

`ShareSheet`: `UIViewControllerRepresentable` wrapping `UIActivityViewController(activityItems: [URL], applicationActivities: nil)`. No completion side effects required.

Provide `#Preview`s (default + `.dynamicTypeSize(.accessibility5)`). B must not import SwiftData.

## 6. Orchestrator integration

- `RootRouter.makeExportService() -> ExportService?`: `guard let store, let puffStore, let targetStore, let cravingStore` → `ExportService(onboardingStore: store, puffStore:, targetStore:, cravingStore:)`.
- `RootTabView` gains a third `.tabItem { Label("Settings", systemImage: "gearshape") }` presenting `SettingsView(makeExport:)`.
- `#if DEBUG` launch arg `-showSettings` routes straight to `SettingsView` for simulator visual validation (simctl has no tap primitive).

## 7. Acceptance (Agent C + orchestrator)

1. Debug + Release build clean; full `xcodebuild test` green.
2. `ExportRoundTripTests`: JSON encode → decode → `==` source bundle, over a fixture with estimates, a nil-outcome craving, an open (nil `endedAt`) craving, and every `DailyTargetSource`.
3. `CSVExporterTests`: exact headers; RFC-4180 quoting (inject a value needing quoting/escaping and assert the doubling); ISO-8601 dates; `is_estimate` column present and correct; nil `ended_at`/`outcome` render empty; row counts match.
4. `ExportServiceTests`: `buildBundle()` maps all four entities from in-memory stores; `exportAll()` returns 5 URLs that exist on disk with the right names.
5. `PurityGateTests` (or shell in report): `grep -rn "import SwiftData" Puffley/Export` and `grep -rn "@Model" Puffley/Export` both return zero.
6. Privacy string present verbatim.
7. Settings screen visually verified on-device at default **and** accessibility XXL; share sheet presents with JSON + 4 CSVs; a CSV opens with correct columns.

Do not begin Phase 8 (Polish). Do not auto-clean worktrees.
