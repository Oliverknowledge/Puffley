import Foundation

/// "Cravings delayed this week" metric (contract §2). Pure, derived from raw
/// `Craving` records — no new storage, no fabricated outcomes.
public struct CravingWeekMetrics: Equatable, Sendable {
    /// Cravings this week whose recorded outcome was `.resisted` ("passed").
    public let cravingsDelayed: Int
    /// Whole minutes of space created across those resisted cravings.
    public let minutesOfSpace: Int

    public static let empty = CravingWeekMetrics(cravingsDelayed: 0, minutesOfSpace: 0)

    public init(cravingsDelayed: Int, minutesOfSpace: Int) {
        self.cravingsDelayed = cravingsDelayed
        self.minutesOfSpace = minutesOfSpace
    }
}

public enum CravingMetrics {
    /// Derivation per contract §2. Window is `[startOfWeek(now), now]`, the week
    /// boundary taken from `calendar` (its `firstWeekday`). Only `.resisted`
    /// cravings count; `.gaveIn` and `nil` outcomes are excluded here (never
    /// framed as failure — they remain equal-weight in the raw records). Space
    /// per resisted craving is the elapsed delay, capped at the chosen duration:
    /// `min(endedAt − startedAt, delayMinutes·60)` when ended, else the full
    /// `delayMinutes·60`, floored to whole minutes.
    public static func thisWeek(cravings: [Craving], now: Date, calendar: Calendar) -> CravingWeekMetrics {
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
            ?? calendar.startOfDay(for: now)

        let resisted = cravings.filter {
            $0.outcome == .resisted && $0.timestamp >= startOfWeek && $0.timestamp <= now
        }

        let minutes = resisted.reduce(0) { total, craving in
            let cap = TimeInterval(craving.delayMinutes * 60)
            let elapsed: TimeInterval
            if let endedAt = craving.endedAt {
                elapsed = min(max(0, endedAt.timeIntervalSince(craving.startedAt)), cap)
            } else {
                elapsed = cap
            }
            return total + Int(elapsed / 60)
        }

        return CravingWeekMetrics(cravingsDelayed: resisted.count, minutesOfSpace: minutes)
    }
}
