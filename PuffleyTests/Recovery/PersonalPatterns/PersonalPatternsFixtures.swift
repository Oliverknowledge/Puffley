import Foundation
@testable import Puffley

/// Deterministic fixtures for the Personal Patterns engine tests (personal-patterns
/// contract §3–§6, §10). Reuses `RecoveryFixtures`' fixed UTC calendar and
/// epoch-aligned day/hour builders so every date is derived — nothing reads `Date()`.
enum PPFixtures {

    static var utc: Calendar { RecoveryFixtures.utc }

    static func date(day: Int, hour: Int = 10, minute: Int = 0) -> Date {
        RecoveryFixtures.date(day: day, hour: hour, minute: minute)
    }

    static func now(day: Int, hour: Int = 12) -> Date { RecoveryFixtures.now(day: day, hour: hour) }

    /// A fully specifiable resolved-or-unresolved craving. Defaults to a resolved,
    /// resisted moment so tests opt into only the fields they care about.
    static func craving(day: Int, hour: Int = 10, minute: Int = 0,
                        trigger: CravingTrigger? = nil,
                        used: InterventionKind? = nil,
                        outcome: CravingOutcome? = .resisted,
                        wasPrepared: Bool = false,
                        plan: PlanFollowThrough = .notApplicable,
                        delayMinutes: Int = 5) -> Craving {
        let d = date(day: day, hour: hour, minute: minute)
        return Craving(timestamp: d, delayMinutes: delayMinutes, startedAt: d, endedAt: nil,
                       outcome: outcome, wasPrepared: wasPrepared,
                       recommendedKind: nil, usedKind: used, didEscalate: false,
                       triggerCategory: trigger,
                       triggerSource: trigger == nil ? .none : .onDevice,
                       planFollowThrough: plan)
    }
}
