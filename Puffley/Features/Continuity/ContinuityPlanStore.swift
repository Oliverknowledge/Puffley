import Foundation

/// Read access to the imported plan. **Everything that responds to the patient takes
/// this, not `ContinuityPlanStore`** — the craving path, the refusal copy, the
/// screener. There is no write method on it, so "patient input can never write to
/// the plan store" is a property of the types rather than a rule someone has to
/// remember.
public protocol ContinuityPlanReading: Sendable {
    /// The imported plan, expired or not. `nil` when none has ever been imported.
    func currentPlan() throws -> ContinuityPlan?
}

public extension ContinuityPlanReading {
    /// The plan **if it still speaks for the clinician**. This is the accessor every
    /// behavioural decision uses.
    ///
    /// Failures collapse to `nil` on purpose: a store that will not open, JSON that
    /// no longer validates, and a plan whose review date has passed all mean the
    /// same thing — Puffley is standalone again, which refuses more rather than
    /// less. There is no path here where a broken plan becomes a permissive one.
    func activePlan(now: Date = Date()) -> ContinuityPlan? {
        guard let plan = try? currentPlan(), plan.isActive(now: now) else { return nil }
        return plan
    }
}

/// Write access, held only by the import path (`ContinuityPlanImporter` and the
/// import screen). One active plan: a re-import of the same `planId`, or of any
/// other, replaces what is there rather than accumulating.
public protocol ContinuityPlanStore: ContinuityPlanReading {
    func replace(with plan: ContinuityPlan) throws
    func removePlan() throws
}

/// Offline-safe store for previews and tests, and the fallback when SwiftData will
/// not open — a plan that cannot be persisted must still not become a permission.
public final class InMemoryContinuityPlanStore: ContinuityPlanStore, @unchecked Sendable {
    private var plan: ContinuityPlan?
    private let lock = NSLock()

    public init(_ plan: ContinuityPlan? = nil) { self.plan = plan }

    public func currentPlan() -> ContinuityPlan? {
        lock.lock(); defer { lock.unlock() }
        return plan
    }

    public func replace(with plan: ContinuityPlan) {
        lock.lock(); defer { lock.unlock() }
        self.plan = plan
    }

    public func removePlan() {
        lock.lock(); defer { lock.unlock() }
        plan = nil
    }
}

/// The one door a plan comes in through: decode, validate, then store — in that
/// order, so nothing is written until the whole document has survived.
public struct ContinuityPlanImporter: Sendable {
    private let store: ContinuityPlanStore

    public init(store: ContinuityPlanStore) { self.store = store }

    /// - Parameter code: a scanned `puffley://plan?…` URL, or the payload pasted on
    ///   its own. Both take the identical validation path.
    @discardableResult
    public func callAsFunction(code: String, now: Date = Date()) -> Result<ContinuityPlan, ContinuityPlanError> {
        let plan: ContinuityPlan
        do {
            plan = try ContinuityPlanCode.decode(code)
        } catch let error as ContinuityPlanError {
            return .failure(error)
        } catch {
            return .failure(.undecodablePayload)
        }
        // A plan that is already past its review is refused at the door rather than
        // stored inert, so nobody leaves the appointment believing it took.
        guard plan.isActive(now: now) else { return .failure(.alreadyExpired) }

        do { try store.replace(with: plan) } catch { return .failure(.couldNotSave) }
        return .success(plan)
    }
}
