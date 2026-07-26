import XCTest
@testable import Puffley

/// `DelayTimer` correctness — rule 2, the load-bearing item: `remaining`/
/// `isComplete` must be pure functions of `(startedAt, minutes, now)`, never
/// accumulated ticks and never a captured `Date()`.
final class DelayTimerTests: XCTestCase {

    private let startedAt = Date(timeIntervalSince1970: 1_704_110_400) // fixed instant

    func testRemainingAtStartEqualsTotalDuration() {
        let remaining = DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: startedAt)
        XCTAssertEqual(remaining, 5 * 60)
        XCTAssertFalse(DelayTimer.isComplete(startedAt: startedAt, minutes: 5, now: startedAt))
    }

    func testRemainingAtExactDurationIsZeroAndComplete() {
        let now = startedAt.addingTimeInterval(5 * 60)
        XCTAssertEqual(DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: now), 0)
        XCTAssertTrue(DelayTimer.isComplete(startedAt: startedAt, minutes: 5, now: now))
    }

    /// The load-bearing scenario: the app is backgrounded for the entire
    /// delay (and then some — simulating a late foreground return), with no
    /// ticks ever having fired while backgrounded. A single call must still
    /// report complete.
    func testBackgroundedForTheFullDurationStillCompletesOnForegroundReturn() {
        let now = startedAt.addingTimeInterval(5 * 60 + 45) // full duration + slack
        XCTAssertEqual(DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: now), 0)
        XCTAssertTrue(DelayTimer.isComplete(startedAt: startedAt, minutes: 5, now: now))
    }

    func testPartialElapsedReturnsTheCorrectRemainder() {
        let now = startedAt.addingTimeInterval(2 * 60) // 2 of 5 minutes elapsed
        XCTAssertEqual(DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: now), 3 * 60)
        XCTAssertFalse(DelayTimer.isComplete(startedAt: startedAt, minutes: 5, now: now))
    }

    /// A backward clock jump (device clock correction, DST edge case) must
    /// never inflate `remaining` past the original total.
    func testClockJumpBackwardDoesNotExtendRemainingBeyondTotal() {
        let now = startedAt.addingTimeInterval(-3600) // an hour "before" start
        XCTAssertEqual(DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: now), 5 * 60,
                        "must clamp to the total, not grow past it")
    }

    func testRemainingIsNeverNegativeArbitrarilyFarPastCompletion() {
        let now = startedAt.addingTimeInterval(60 * 60 * 24) // a day later
        XCTAssertEqual(DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: now), 0)
        XCTAssertGreaterThanOrEqual(DelayTimer.remaining(startedAt: startedAt, minutes: 5, now: now), 0)
    }

    func testEachDurationPresetComputesItsOwnTotal() {
        for duration in DelayDuration.allCases {
            let remaining = DelayTimer.remaining(startedAt: startedAt, minutes: duration.minutes, now: startedAt)
            XCTAssertEqual(remaining, TimeInterval(duration.minutes * 60), "\(duration)")
        }
    }
}
