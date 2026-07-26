import Foundation

/// Drives the vaping-session UI (start → active → end/confirm). SKELETON:
/// signatures are frozen so Agent A can build the views; Agent B replaces the
/// stub bodies with real `SessionService` calls (contract §3, §4). Wall-clock
/// elapsed time is a pure function of `startedAt` and the clock — no accumulated
/// ticks (mirrors the craving `DelayTimer` rule).
@MainActor
@Observable
public final class SessionState {

    public enum Phase: Equatable, Sendable { case idle, active, confirming }

    public private(set) var phase: Phase = .idle
    public private(set) var session: VapeSession?
    /// Live count of puffs logged in the current session (from tagged PuffEntries).
    public private(set) var puffCount: Int = 0
    /// The estimate the user is confirming/editing on end; never below `puffCount`.
    public var estimatedTotal: Int = 0

    /// Set when a service call fails, so the UI can surface it instead of a
    /// silent no-op. Additive to the frozen API — Agent A may ignore it.
    public private(set) var lastError: String?

    private let clock: () -> Date
    private let sessionService: SessionService?
    private let puffLoggingService: PuffLoggingService?

    /// The `clock`-only initialiser is preserved for previews and Agent A's
    /// bindings. The orchestrator injects the real services; without them the
    /// state is inert (preview mode) and drives no storage.
    public init(sessionService: SessionService? = nil,
                puffLoggingService: PuffLoggingService? = nil,
                clock: @escaping () -> Date = Date.init) {
        self.sessionService = sessionService
        self.puffLoggingService = puffLoggingService
        self.clock = clock
    }

    /// Elapsed wall-clock seconds since the session started (0 when idle).
    public func elapsed(now: Date? = nil) -> TimeInterval {
        guard let session else { return 0 }
        return max(0, (now ?? clock()).timeIntervalSince(session.startedAt))
    }

    // MARK: - Actions (over the shared services; contract §3)

    /// Opens a session (`.app` source) and moves to `.active`. If one is already
    /// open, `SessionService.start` returns it — no second active session (§5).
    public func start() {
        lastError = nil
        guard let sessionService else { phase = .active; return }
        do {
            let started = try sessionService.start(source: .app)
            session = started
            puffCount = (try? sessionService.loggedPuffCount(inSession: started.id)) ?? 0
            estimatedTotal = puffCount
            phase = .active
            // Best-effort Live Activity mirroring the session (no-ops when
            // Live Activities are disabled).
            LiveActivityController.startSession(sessionID: started.id,
                                                startedAt: started.startedAt,
                                                puffCount: puffCount)
        } catch {
            lastError = "Couldn't start a session."
        }
    }

    /// Logs one puff into the active session and refreshes the live count from
    /// the store (the entry is stamped with the session id by the service).
    public func logPuff() {
        lastError = nil
        guard let puffLoggingService, let sessionService, let session else {
            puffCount += 1   // preview / inert mode
            return
        }
        do {
            _ = try puffLoggingService.logSingle()
            puffCount = try sessionService.loggedPuffCount(inSession: session.id)
            let id = session.id, count = puffCount
            Task { await LiveActivityController.updateSession(sessionID: id, puffCount: count) }
        } catch {
            lastError = "Couldn't log that puff."
        }
    }

    /// Moves to the confirm step, seeding the estimate at the logged count so it
    /// can never be confirmed below what's already recorded (contract §1).
    public func requestEnd() { estimatedTotal = max(estimatedTotal, puffCount); phase = .confirming }

    /// Ends the session with the confirmed estimate and returns to `.idle`.
    public func confirmEnd() {
        lastError = nil
        guard let sessionService, let session else {
            resetToIdle(); return
        }
        do {
            _ = try sessionService.end(estimatedTotal: estimatedTotal)
            let id = session.id
            Task { await LiveActivityController.endSession(sessionID: id) }
            resetToIdle()
        } catch {
            lastError = "Couldn't end the session."
        }
    }

    public func cancelEnd() { phase = .active }

    private func resetToIdle() {
        session = nil
        puffCount = 0
        estimatedTotal = 0
        phase = .idle
    }

    public static func preview(_ phase: Phase = .active, puffCount: Int = 4) -> SessionState {
        let s = SessionState()
        s.phase = phase
        s.puffCount = puffCount
        s.estimatedTotal = puffCount
        if phase != .idle {
            s.session = VapeSession(startedAt: Date().addingTimeInterval(-18 * 60), source: .app)
        }
        return s
    }
}
