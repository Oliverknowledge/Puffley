import Foundation

/// The single place a puff is appended to storage — reused by the app UI and
/// by every App Intent (contract §3, §5). It reuses `PuffStore` only and holds
/// **no taper logic**: it never reads a target, never derives a plan. Each
/// deliberate call appends exactly one `PuffEntry`; rapid repeats all count.
///
/// When a session is open, the appended entry is stamped with that session's
/// `id` so it counts once — both toward the day (Today/Progress) and toward the
/// session's displayed total. A session never adds a separate count (contract
/// §1, no double-counting).
public struct PuffLoggingService: Sendable {
    private let puffStore: PuffStore
    private let sessionStore: VapeSessionStore
    private let clock: @Sendable () -> Date

    public init(puffStore: PuffStore, sessionStore: VapeSessionStore,
                clock: @escaping @Sendable () -> Date = Date.init) {
        self.puffStore = puffStore
        self.sessionStore = sessionStore
        self.clock = clock
    }

    /// `+1` exact. Stamped with the active session if one is open. Returns the
    /// new whole-day count (all entries sharing today's calendar day).
    @discardableResult
    public func logSingle() throws -> Int {
        try append(count: 1, isEstimate: false)
    }

    /// `+5` estimate. Stamped with the active session if one is open. Returns
    /// the new whole-day count.
    @discardableResult
    public func logBatch() throws -> Int {
        try append(count: 5, isEstimate: true)
    }

    /// A past puff the user forgot to log. Always an estimate, always standalone
    /// (it belongs to its own past moment, not the currently open session).
    public func logRetroactive(count: Int, at date: Date) throws {
        let clamped = max(1, count)
        try puffStore.append(PuffEntry(timestamp: date, count: clamped, isEstimate: true, sessionId: nil))
    }

    /// Appends one entry stamped with the active session (if any) and returns
    /// the resulting whole-day count.
    private func append(count: Int, isEstimate: Bool) throws -> Int {
        let now = clock()
        let sessionId = try sessionStore.activeSession()?.id
        try puffStore.append(PuffEntry(timestamp: now, count: count, isEstimate: isEstimate, sessionId: sessionId))
        return try puffStore.entries(onDayOf: now, calendar: .current).reduce(0) { $0 + $1.count }
    }
}
