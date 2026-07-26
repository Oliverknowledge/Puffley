import Foundation
@testable import Puffley

/// Deterministic fixtures for the RecoveryEngine tests (contract §1–§6). A fixed
/// UTC gregorian calendar and epoch-aligned day/hour builders, mirroring
/// `CravingMetricsTests`' style: every date is derived, nothing reads `Date()`.
enum RecoveryFixtures {

    /// Fixed UTC gregorian, week starting Monday. UTC keeps `startOfDay` and the
    /// hour component free of DST so day/bucket boundaries are exactly predictable.
    static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    /// 2023-11-01 00:00:00 UTC — an exact UTC midnight (epoch multiple of 86400).
    static let base = Date(timeIntervalSince1970: 1_698_796_800)

    /// A date at `day` days and `hour` hours (+`minute`) after `base`, in UTC.
    static func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        base.addingTimeInterval(TimeInterval(day * 86_400 + hour * 3_600 + minute * 60))
    }

    /// `now` fixed at midday of `day` so trailing same-day events stay in range.
    static func now(day: Int, hour: Int = 12) -> Date { date(day: day, hour: hour) }

    static func puff(day: Int, hour: Int, minute: Int = 0,
                     count: Int = 1, isEstimate: Bool = false) -> PuffEntry {
        PuffEntry(timestamp: date(day: day, hour: hour, minute: minute),
                  count: count, isEstimate: isEstimate)
    }

    static func craving(day: Int, hour: Int, minute: Int = 0,
                        outcome: CravingOutcome? = nil, wasPrepared: Bool = false,
                        delayMinutes: Int = 5) -> Craving {
        let d = date(day: day, hour: hour, minute: minute)
        return Craving(timestamp: d, delayMinutes: delayMinutes, startedAt: d,
                       endedAt: nil, outcome: outcome, wasPrepared: wasPrepared)
    }

    /// `n` puffs, one per day at `hour`, on days `startDay ..< startDay+n`.
    static func dailyPuffs(count n: Int, hour: Int, startDay: Int = 0) -> [PuffEntry] {
        (0..<n).map { puff(day: startDay + $0, hour: hour) }
    }

    /// `n` puffs all on the same `day` at `hour` (adds to one bucket, one day).
    static func burst(count n: Int, day: Int, hour: Int) -> [PuffEntry] {
        (0..<n).map { _ in puff(day: day, hour: hour) }
    }
}
