import XCTest
@testable import Puffley

/// §1.2–§1.3 — the risk-event set and the local-time bucketing: each event is
/// weight 1 (count/isEstimate ignored), and buckets follow the wall-clock local
/// hour under the injected calendar's timezone (no DST re-correction).
final class RecoveryBucketingTests: XCTestCase {

    private let cal = RecoveryFixtures.utc

    // MARK: - Weighting: every event is weight 1

    func testCountAndIsEstimateAreIgnoredEachEventWeighsOne() throws {
        // One +5 estimate and one +1 exact both contribute exactly 1 to their bucket.
        let puffs = [
            RecoveryFixtures.puff(day: 0, hour: 16, count: 5, isEstimate: true),
            RecoveryFixtures.puff(day: 0, hour: 17, count: 1, isEstimate: false),
        ]
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 1), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 2, "two events, weight 1 each — count is never summed")
        XCTAssertEqual(insight.evidence.bucketCounts[8], 2, "hours 16 and 17 both land in bucket 8 (16–18)")
    }

    func testCravingStartedAtJoinsTheEventSet() throws {
        let puffs = [RecoveryFixtures.puff(day: 0, hour: 4)]
        let cravings = [RecoveryFixtures.craving(day: 0, hour: 4, outcome: .resisted)]
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: cravings,
                                             now: RecoveryFixtures.now(day: 1), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 2, "E = puff timestamps ∪ craving startedAt")
        XCTAssertEqual(insight.evidence.bucketCounts[2], 2, "hour 4 → bucket 2 (4–6)")
    }

    // MARK: - Bucket index mapping (floor(hour / bucketHours))

    func testHourToBucketMappingAcrossTheDay() throws {
        let puffs = [
            RecoveryFixtures.puff(day: 0, hour: 0),   // bucket 0
            RecoveryFixtures.puff(day: 0, hour: 1),   // bucket 0
            RecoveryFixtures.puff(day: 0, hour: 2),   // bucket 1
            RecoveryFixtures.puff(day: 0, hour: 15),  // bucket 7
            RecoveryFixtures.puff(day: 0, hour: 23),  // bucket 11
        ]
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 1), calendar: cal)
        XCTAssertEqual(insight.evidence.bucketCounts.count, 12, "12 buckets/day at the default 2h width")
        XCTAssertEqual(insight.evidence.bucketCounts[0], 2, "hours 0 and 1 → bucket 0")
        XCTAssertEqual(insight.evidence.bucketCounts[1], 1, "hour 2 → bucket 1")
        XCTAssertEqual(insight.evidence.bucketCounts[7], 1, "hour 15 → bucket 7 (14–16)")
        XCTAssertEqual(insight.evidence.bucketCounts[11], 1, "hour 23 → bucket 11 (22–24)")
    }

    func testConfigurableBucketWidthChangesBucketCount() throws {
        let config = RecoveryConfig(bucketHours: 4)
        let puffs = [RecoveryFixtures.puff(day: 0, hour: 5)] // 5/4 = bucket 1
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 1), calendar: cal, config: config)
        XCTAssertEqual(insight.evidence.bucketCounts.count, 6, "24h / 4h = 6 buckets")
        XCTAssertEqual(insight.evidence.bucketHours, 4)
        XCTAssertEqual(insight.evidence.bucketCounts[1], 1, "hour 5 → bucket 1 (4–8)")
    }

    // MARK: - Timezone / DST: the experienced wall-clock hour buckets the event

    func testTimezoneChangesBucketForTheSameInstant() throws {
        // A single absolute instant buckets differently under UTC vs a US calendar,
        // proving the *local* hour (not UTC) drives the bucket.
        let instant = RecoveryFixtures.date(day: 0, hour: 2) // 02:00 UTC
        let puffUTC = PuffEntry(timestamp: instant, count: 1, isEstimate: false)

        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")! // 02:00 UTC = 21:00 (day -1) EST/EDT-ish

        let utcInsight = RecoveryEngine.insight(puffs: [puffUTC], cravings: [],
                                                now: RecoveryFixtures.now(day: 1), calendar: cal)
        let nyInsight = RecoveryEngine.insight(puffs: [puffUTC], cravings: [],
                                               now: RecoveryFixtures.now(day: 1), calendar: ny)
        XCTAssertEqual(utcInsight.evidence.bucketCounts[1], 1, "02:00 UTC → bucket 1 under UTC")
        // 02:00Z is the previous local evening in New York — a late-evening bucket, not bucket 1.
        XCTAssertEqual(nyInsight.evidence.bucketCounts[1], 0, "same instant is not an early-morning bucket in New York")
        XCTAssertEqual(nyInsight.evidence.totalEvents, 1)
    }

    func testDSTEventsBucketByExperiencedLocalHour() throws {
        // Same wall-clock local hour (16:30) on a summer (EDT) and a winter (EST)
        // day both land in bucket 8 — the experienced hour, never DST-corrected.
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!

        func localDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
            var comps = DateComponents()
            comps.year = year; comps.month = month; comps.day = day
            comps.hour = hour; comps.minute = minute
            return ny.date(from: comps)!
        }

        let summer = PuffEntry(timestamp: localDate(year: 2023, month: 7, day: 15, hour: 16, minute: 30),
                               count: 1, isEstimate: false) // EDT
        let winter = PuffEntry(timestamp: localDate(year: 2023, month: 1, day: 15, hour: 16, minute: 30),
                               count: 1, isEstimate: false) // EST

        let insight = RecoveryEngine.insight(puffs: [summer, winter], cravings: [],
                                             now: localDate(year: 2023, month: 8, day: 1, hour: 12, minute: 0),
                                             calendar: ny)
        XCTAssertEqual(insight.evidence.bucketCounts[8], 2, "16:30 local buckets to 8 (16–18) in both EDT and EST")
    }

    // MARK: - Determinism

    func testInputOrderDoesNotChangeTheResult() throws {
        let puffs = RecoveryFixtures.dailyPuffs(count: 12, hour: 16)
            + RecoveryFixtures.dailyPuffs(count: 3, hour: 8)
        let now = RecoveryFixtures.now(day: 13)
        let forward = RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: cal)
        let reversed = RecoveryEngine.insight(puffs: puffs.reversed(), cravings: [], now: now, calendar: cal)
        XCTAssertEqual(forward, reversed, "same inputs in any order → identical output")
    }
}
