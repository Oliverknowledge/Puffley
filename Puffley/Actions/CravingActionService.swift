import Foundation

/// Errors surfaced by `CravingActionService`. Never swallowed (contract §5).
public enum CravingActionError: Error, Sendable {
    case cravingNotFound(UUID)
}

/// The single place a craving+delay is created or resolved — reused by the app
/// craving flow and by the report-craving / start-delay App Intents (contract
/// §3). A craving *is* a delay (it always carries `startedAt` + `delayMinutes`,
/// contract §2); there is no craving without a delay. Non-punitive by
/// construction: `.gaveIn` is stored as equal-weight data, never as a failure.
public struct CravingActionService: Sendable {
    private let cravingStore: CravingStore
    private let clock: @Sendable () -> Date

    public init(cravingStore: CravingStore,
                clock: @escaping @Sendable () -> Date = Date.init) {
        self.cravingStore = cravingStore
        self.clock = clock
    }

    /// Creates a craving and its delay, starting now. Records the chosen
    /// duration as last-used when it maps to a preset (rule 7).
    public func startDelay(minutes: Int) throws -> Craving {
        let now = clock()
        let craving = Craving(timestamp: now, delayMinutes: minutes, startedAt: now)
        try cravingStore.append(craving)
        if let preset = DelayDuration(rawValue: minutes) {
            try cravingStore.setLastUsedDuration(preset)
        }
        return craving
    }

    /// Records the outcome of a craving. Idempotent by id: once an outcome is
    /// set, a second call is a no-op (the first outcome stands, contract §5).
    /// Throws if the id is unknown — a record for a craving that does not exist
    /// is a real error, not something to swallow.
    public func record(_ id: UUID, outcome: CravingOutcome) throws {
        guard let existing = try cravingStore.all().first(where: { $0.id == id }) else {
            throw CravingActionError.cravingNotFound(id)
        }
        guard existing.outcome == nil else { return }
        var updated = existing
        updated.outcome = outcome
        if updated.endedAt == nil { updated.endedAt = clock() }
        try cravingStore.update(updated)
    }
}
