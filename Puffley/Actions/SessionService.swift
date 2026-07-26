import Foundation

/// Errors surfaced by `SessionService`. Never swallowed — an intent that fails
/// to end a session should tell the system so (contract §5).
public enum SessionServiceError: Error, Sendable {
    /// `end` was called with no session ever started. (Ending an *already-ended*
    /// session is a no-op that returns the last session — see `end`.)
    case noSessionToEnd
}

/// The single place a vaping session is opened, closed, or recovered — reused
/// by the app UI and by the start/end App Intents (contract §3). Sessions are
/// grouping metadata; the counting lives entirely on `PuffEntry` rows stamped
/// with the session id (contract §1). This service holds **no taper logic**.
public struct SessionService: Sendable {
    private let sessionStore: VapeSessionStore
    private let puffStore: PuffStore
    private let clock: @Sendable () -> Date

    public init(sessionStore: VapeSessionStore, puffStore: PuffStore,
                clock: @escaping @Sendable () -> Date = Date.init) {
        self.sessionStore = sessionStore
        self.puffStore = puffStore
        self.clock = clock
    }

    /// Starts a session. If one is already open, that existing session is
    /// returned unchanged — there is never a second active session (§5).
    public func start(source: SessionSource) throws -> VapeSession {
        if let existing = try sessionStore.activeSession() { return existing }
        let session = VapeSession(startedAt: clock(), source: source)
        try sessionStore.append(session)
        return session
    }

    /// Ends the open session, confirming/editing its estimated total.
    ///
    /// If `estimatedTotal` exceeds the puffs already logged in the session, the
    /// **positive delta is written as ONE estimated `PuffEntry`** stamped with
    /// the session id at `endedAt` — so the total is never below what's logged
    /// and nothing is double-counted (contract §1). Passing `nil` (or a total
    /// ≤ logged) writes no extra entry.
    ///
    /// Idempotent: calling `end` again after the session is closed finds no open
    /// session and returns the most-recently-ended one without writing anything.
    @discardableResult
    public func end(estimatedTotal: Int?) throws -> VapeSession {
        let now = clock()
        guard let active = try sessionStore.activeSession() else {
            if let last = try mostRecentEndedSession() { return last }
            throw SessionServiceError.noSessionToEnd
        }

        let logged = try loggedPuffCount(inSession: active.id)
        var ended = active
        ended.endedAt = now

        if let target = estimatedTotal {
            let delta = max(target, logged) - logged
            if delta > 0 {
                try puffStore.append(PuffEntry(timestamp: now, count: delta,
                                               isEstimate: true, sessionId: active.id))
                ended.isEstimated = true
            }
        }

        try sessionStore.update(ended)
        return ended
    }

    /// Lazily auto-closes any session left open from a previous day (contract
    /// §1) — mirrors the taper plan's lazy-close rule. `endedAt` becomes
    /// 23:59:59 of the session's start day; `source` is unchanged and **no**
    /// estimate delta is added. Safe to call repeatedly.
    public func recoverStaleSessions(calendar: Calendar = .current) throws {
        let startOfToday = calendar.startOfDay(for: clock())
        for session in try sessionStore.all()
        where session.endedAt == nil && session.startedAt < startOfToday {
            var closed = session
            let startDay = calendar.startOfDay(for: session.startedAt)
            let endOfStartDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startDay)
            closed.endedAt = endOfStartDay ?? session.startedAt
            try sessionStore.update(closed)
        }
    }

    /// Sum of `count` over the session's stamped `PuffEntry`s — the session's
    /// displayed total (contract §1). No aggregate is stored.
    public func loggedPuffCount(inSession id: UUID) throws -> Int {
        try puffStore.entries(inSession: id).reduce(0) { $0 + $1.count }
    }

    private func mostRecentEndedSession() throws -> VapeSession? {
        try sessionStore.all()
            .filter { $0.endedAt != nil }
            .max(by: { ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast) })
    }
}
