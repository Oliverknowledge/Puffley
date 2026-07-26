import XCTest
@testable import Puffley

/// The goal layer must produce honest, self-reported outcomes per mode and default
/// to gradual reduction (the app's existing behaviour). No clinical claims.
final class RecoveryGoalTests: XCTestCase {

    private let cal = Calendar(identifier: .gregorian)

    func testDefaultIsGradualReduction() {
        XCTAssertEqual(RecoveryGoal().mode, .gradualReduction)
        XCTAssertEqual(RecoveryGoal.fromIntent(nil).mode, .gradualReduction)
        XCTAssertEqual(RecoveryGoal.fromIntent(.quitEventually).mode, .zeroByDate)
        XCTAssertEqual(RecoveryGoal.fromIntent(.cutDown).mode, .gradualReduction)
    }

    func testGradualReductionZeroDayIsNotHundredPercent() {
        // A fresh install (0 logged today) must NOT claim "100% fewer".
        let out = RecoveryGoalMetric.outcome(goal: RecoveryGoal(mode: .gradualReduction),
                                             todayEstimate: 0, baseline: 60)
        XCTAssertFalse(out.headline.contains("%"), "no percentage claim from a single zero day: \(out.headline)")
        XCTAssertTrue(out.headline.lowercased().contains("nothing logged"))
    }

    func testGradualReductionPercent() {
        let out = RecoveryGoalMetric.outcome(goal: RecoveryGoal(mode: .gradualReduction),
                                             todayEstimate: 24, baseline: 60)
        XCTAssertTrue(out.headline.contains("60%"), "60→24 is 60% fewer: \(out.headline)")
        XCTAssertTrue(out.caption.lowercased().contains("self-reported"))
    }

    func testZeroByDateCountsDown() {
        let now = Date()
        let target = cal.date(byAdding: .day, value: 10, to: now)!
        let out = RecoveryGoalMetric.outcome(goal: RecoveryGoal(mode: .zeroByDate, targetDate: target),
                                             todayEstimate: 12, baseline: 60, now: now, calendar: cal)
        XCTAssertTrue(out.headline.contains("10 days to your quit day"), out.headline)
    }

    func testZeroByDateWithoutDatePromptsForOne() {
        let out = RecoveryGoalMetric.outcome(goal: RecoveryGoal(mode: .zeroByDate, targetDate: nil),
                                             todayEstimate: 12, baseline: 60)
        XCTAssertTrue(out.headline.lowercased().contains("pick your quit day"))
    }

    func testRelapsePreventionCountsDaysOff() {
        let now = Date()
        let since = cal.date(byAdding: .day, value: -9, to: now)!
        let out = RecoveryGoalMetric.outcome(goal: RecoveryGoal(mode: .relapsePrevention, targetDate: since),
                                             todayEstimate: 0, baseline: 60, now: now, calendar: cal)
        XCTAssertTrue(out.headline.contains("9 days staying off"), out.headline)
    }

    func testStoreRoundtrips() {
        let d = UserDefaults(suiteName: "test.goal.\(UUID().uuidString)")!
        let store = RecoveryGoalStore(defaults: d)
        XCTAssertNil(store.load())
        let goal = RecoveryGoal(mode: .zeroByDate, targetDate: Date())
        store.save(goal)
        XCTAssertEqual(store.load()?.mode, .zeroByDate)
        store.clear()
        XCTAssertNil(store.load())
    }
}
