import Foundation

/// The recovery outcome the person is working toward. Optional and additive — it
/// sits above the existing taper/learning; it never changes what the engine does,
/// only what Puffley shows about *progress toward the user's own goal*. Default is
/// gradual reduction, which matches the app's existing behaviour exactly.
public enum RecoveryGoalMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Fewer, at a gentle pace (the current taper behaviour).
    case gradualReduction
    /// Down to zero by a date the user chooses.
    case zeroByDate
    /// Already stopped — staying off, one day at a time.
    case relapsePrevention

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gradualReduction: "Cut down gradually"
        case .zeroByDate: "Quit by a date"
        case .relapsePrevention: "Stay off — relapse prevention"
        }
    }

    public var subtitle: String {
        switch self {
        case .gradualReduction: "Fewer, at a pace that feels doable."
        case .zeroByDate: "Head to zero by a day you choose."
        case .relapsePrevention: "You've stopped — Puffley helps you stay off."
        }
    }
}

public struct RecoveryGoal: Codable, Equatable, Sendable {
    public var mode: RecoveryGoalMode
    /// For `zeroByDate` this is the chosen quit day; for `relapsePrevention` it's the
    /// day the user stopped. Unused for gradual reduction.
    public var targetDate: Date?

    public init(mode: RecoveryGoalMode = .gradualReduction, targetDate: Date? = nil) {
        self.mode = mode
        self.targetDate = targetDate
    }

    /// Map the onboarding win-intent to a sensible default goal, so the goal isn't a
    /// cold start. `quitEventually` → quit-by (date chosen later); everything else →
    /// gradual reduction. Never guesses a date.
    public static func fromIntent(_ intent: WinIntent?) -> RecoveryGoal {
        switch intent {
        case .quitEventually: RecoveryGoal(mode: .zeroByDate)
        default: RecoveryGoal(mode: .gradualReduction)
        }
    }
}

/// One honest, self-reported outcome per mode — computed from the person's OWN logs
/// and their chosen goal. Pure and testable. Never a clinical claim.
public struct GoalOutcome: Equatable, Sendable {
    public let headline: String
    public let caption: String      // always names the honest basis (self-reported)
}

/// UserDefaults-backed goal store. Additive: a fresh install has no goal → the app
/// behaves exactly as it does today (gradual reduction) until the user chooses one.
/// Reading a recovery goal off a clinician's plan.
///
/// **Deliberately almost never fires.** The only case where a plan establishes a
/// quit-by date is one where the clinician named a target of *zero* and a date to reach
/// it by — both stated, neither inferred. Everything else is gradual reduction, which
/// is also what a plan with no taper at all produces.
///
/// The temptation is to read "quit", "stop" or "off it completely" out of the goal
/// sentence and flip the mode. That is inference, not extraction: "I'd like to quit
/// eventually" in a conversation about cutting down to five a day is not a quit-by
/// date, and a wrong mode changes what the Passport tells someone about their own
/// progress. `RecoveryGoal.fromIntent` is already dead code because that same
/// inference was judged wrong once before.
public enum RecoveryGoalDerivation {
    public static func goal(from plan: ContinuityPlan) -> RecoveryGoal {
        guard let target = plan.taper?.targetPerDay?.value, target == 0,
              let date = plan.reviewDate else {
            return RecoveryGoal(mode: .gradualReduction)
        }
        return RecoveryGoal(mode: .zeroByDate, targetDate: date)
    }
}

public final class RecoveryGoalStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "recovery.goal.v1"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// The stored goal, or `nil` if the user hasn't set one yet.
    public func load() -> RecoveryGoal? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(RecoveryGoal.self, from: data)
    }

    public func save(_ goal: RecoveryGoal) {
        if let data = try? JSONEncoder().encode(goal) { defaults.set(data, forKey: key) }
    }

    public func clear() { defaults.removeObject(forKey: key) }
}

public enum RecoveryGoalMetric {
    /// - Parameters:
    ///   - todayEstimate: today's self-reported count.
    ///   - baseline: the person's starting daily number.
    public static func outcome(goal: RecoveryGoal, todayEstimate: Int, baseline: Int,
                               now: Date = Date(), calendar: Calendar = .current) -> GoalOutcome {
        switch goal.mode {
        case .gradualReduction:
            // Don't claim a reduction before there's anything to compare. A single
            // zero-log day (e.g. a brand-new install) is not "100% fewer" — say so honestly.
            guard baseline > 0 else {
                return GoalOutcome(headline: "Your starting number will anchor this",
                                   caption: "Log a few days and your trend shows here.")
            }
            guard todayEstimate > 0 else {
                return GoalOutcome(headline: "Nothing logged yet today",
                                   caption: "Your trend builds over a few days — self-reported, not measured.")
            }
            let percent = Int((Double(baseline - todayEstimate) / Double(baseline) * 100).rounded())
            let head = percent > 0 ? "About \(percent)% fewer than when you started"
                                   : "About the same as when you started"
            return GoalOutcome(headline: head, caption: "From your own logs — self-reported, not measured.")

        case .zeroByDate:
            guard let date = goal.targetDate else {
                return GoalOutcome(headline: "Pick your quit day", caption: "Choose a date and Puffley counts you down to zero.")
            }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                               to: calendar.startOfDay(for: date)).day ?? 0
            if days > 0 {
                return GoalOutcome(headline: "\(days) day\(days == 1 ? "" : "s") to your quit day",
                                   caption: "You're at about \(todayEstimate) a day, heading to zero — self-reported.")
            } else if days == 0 {
                return GoalOutcome(headline: "Today's your quit day", caption: "You're at about \(todayEstimate) a day — self-reported.")
            } else {
                return GoalOutcome(headline: "You're past your quit day",
                                   caption: "About \(todayEstimate) a day now — self-reported. You can move the date anytime.")
            }

        case .relapsePrevention:
            guard let since = goal.targetDate else {
                return GoalOutcome(headline: "Mark the day you stopped", caption: "Puffley will count the days you stay off.")
            }
            let days = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: since),
                                                      to: calendar.startOfDay(for: now)).day ?? 0)
            return GoalOutcome(headline: "\(days) day\(days == 1 ? "" : "s") staying off",
                               caption: "Since the day you told Puffley you stopped — self-reported.")
        }
    }
}
