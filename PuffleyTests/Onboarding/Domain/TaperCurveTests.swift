import XCTest
@testable import Puffley

/// Covers `TaperCurve` against R-1 (LOAD-BEARING) in
/// `.omc/plans/puffley-mvp-consensus-plan.md` and contract B1.
final class TaperCurveTests: XCTestCase {

    private let calendar = Calendar(identifier: .gregorian)

    private func plan(baseline: Int, pace: TaperPace, anchorDate: Date) -> TaperPlan {
        TaperPlan(
            anchorValue: Double(baseline),
            anchorDate: anchorDate,
            weeklyReductionRate: pace.weeklyReductionRate,
            floorTarget: 1
        )
    }

    // MARK: Day-0 identity — curveTarget(onboardingDay) == baseline exactly

    func testDay0EqualsBaselineExactlyAcrossBaselinesAndPaces() {
        let onboardingDay = calendar.startOfDay(for: Date())
        for baseline in [1, 20, 60, 200, 500] {
            for pace in TaperPace.allCases {
                let p = plan(baseline: baseline, pace: pace, anchorDate: onboardingDay)
                let target = TaperCurve.curveTarget(on: onboardingDay, plan: p, calendar: calendar)
                XCTAssertEqual(target, baseline, "baseline=\(baseline) pace=\(pace)")
            }
        }
    }

    /// Day-0 identity must hold structurally (`daysSinceAnchor == 0`
    /// because `anchorDate` IS the onboarding day), not because the
    /// `max(0, …)` clamp happened to suppress a negative day count. Query
    /// a moment *before* local midnight on the same calendar day to prove
    /// the un-clamped day count is already 0, not negative.
    func testDay0IdentityDoesNotRelyOnTheClamp() {
        let onboardingDay = calendar.startOfDay(for: Date())
        let p = plan(baseline: 60, pace: .steady, anchorDate: onboardingDay)

        let rawDays = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: p.anchorDate),
            to: calendar.startOfDay(for: onboardingDay)
        ).day
        XCTAssertEqual(rawDays, 0, "unclamped day count on the anchor day must already be 0")

        XCTAssertEqual(TaperCurve.curveTarget(on: onboardingDay, plan: p, calendar: calendar), 60)
    }

    /// A query for a date before the anchor day is the one place the
    /// `max(0, …)` clamp is actually exercised — it is a defensive
    /// assertion against callers, not part of the day-0 mechanism.
    func testDatesBeforeAnchorClampToDaysSinceAnchorZero() {
        let onboardingDay = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: onboardingDay)!
        let p = plan(baseline: 60, pace: .steady, anchorDate: onboardingDay)
        XCTAssertEqual(TaperCurve.curveTarget(on: yesterday, plan: p, calendar: calendar), 60)
    }

    // MARK: fourWeekPreview — round(B * (1-r)^4), hand-computed fixtures

    func testFourWeekPreviewFixtures() {
        let cases: [(baseline: Int, pace: TaperPace, expected: Int)] = [
            (60, .gentle, 49),
            (60, .steady, 39),
            (60, .faster, 31),
            (200, .gentle, 163),
            (200, .steady, 131),
            (200, .faster, 104),
            (20, .gentle, 16),
            (20, .steady, 13),
            (20, .faster, 10),
            (500, .gentle, 407),
            (500, .steady, 328),
            (500, .faster, 261),
            (1, .gentle, 1),
            (1, .steady, 1),
            (1, .faster, 1),
        ]
        for c in cases {
            XCTAssertEqual(
                TaperCurve.fourWeekPreview(baseline: c.baseline, pace: c.pace),
                c.expected,
                "baseline=\(c.baseline) pace=\(c.pace)"
            )
        }
    }

    // MARK: Monotonic decline — target never increases

    func testTargetNeverIncreasesOver180Days() {
        let onboardingDay = calendar.startOfDay(for: Date())
        for baseline in [1, 20, 60, 200, 500] {
            for pace in TaperPace.allCases {
                let p = plan(baseline: baseline, pace: pace, anchorDate: onboardingDay)
                var previous = TaperCurve.curveTarget(on: onboardingDay, plan: p, calendar: calendar)
                for day in 1...180 {
                    let date = calendar.date(byAdding: .day, value: day, to: onboardingDay)!
                    let current = TaperCurve.curveTarget(on: date, plan: p, calendar: calendar)
                    XCTAssertLessThanOrEqual(
                        current, previous,
                        "target increased at day \(day) for baseline=\(baseline) pace=\(pace)"
                    )
                    previous = current
                }
            }
        }
    }

    // MARK: Floor

    func testTargetNeverRendersBelowFloor() {
        let onboardingDay = calendar.startOfDay(for: Date())
        let p = plan(baseline: 20, pace: .faster, anchorDate: onboardingDay)
        let farFuture = calendar.date(byAdding: .day, value: 365, to: onboardingDay)!
        XCTAssertGreaterThanOrEqual(TaperCurve.curveTarget(on: farFuture, plan: p, calendar: calendar), p.floorTarget)
    }
}
