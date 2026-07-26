import Foundation

/// Persists exactly the onboarding slice: the completed `TaperPlan`, the
/// baseline/pace that produced it, and a completion flag. `loadPlan()`
/// returns nil until `markComplete()` has succeeded — "only a completed
/// onboarding writes a plan" holds at the read side, not just by caller
/// discipline at the write side.
public protocol OnboardingStore: Sendable {
    func loadPlan() throws -> TaperPlan?
    func save(plan: TaperPlan, baseline: Int, pace: TaperPace) throws
    func loadIsComplete() throws -> Bool
    func markComplete() throws

    /// Phase 4: overwrites the plan's anchor fields only (baseline/pace/
    /// completion preserved). The behavioural re-anchor offer is the only
    /// caller. No-op if no plan has been saved.
    func updatePlan(_ plan: TaperPlan) throws
}

/// Thrown by `markComplete()` on any conforming store when no plan has
/// been saved yet — calling it out of order is a programming error, not a
/// state to paper over silently.
public enum OnboardingStoreError: Error, Sendable {
    case markCompleteWithoutPlan
}

/// Non-persistent store used by `OnboardingState.preview(...)` and by
/// tests. State is process-local only; nothing here survives relaunch.
public final class InMemoryOnboardingStore: OnboardingStore, @unchecked Sendable {
    private let lock = NSLock()
    private var plan: TaperPlan?
    private var complete = false

    public init() {}

    public func loadPlan() throws -> TaperPlan? {
        lock.lock()
        defer { lock.unlock() }
        return complete ? plan : nil
    }

    public func save(plan: TaperPlan, baseline: Int, pace: TaperPace) throws {
        lock.lock()
        defer { lock.unlock() }
        self.plan = plan
    }

    public func loadIsComplete() throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return complete
    }

    public func markComplete() throws {
        lock.lock()
        defer { lock.unlock() }
        guard plan != nil else { throw OnboardingStoreError.markCompleteWithoutPlan }
        complete = true
    }

    public func updatePlan(_ newPlan: TaperPlan) throws {
        lock.lock()
        defer { lock.unlock() }
        guard plan != nil else { return }
        plan = newPlan
    }
}
