import XCTest
@testable import Puffley

/// A fixed instant and a fixed-timezone calendar, so these tests are
/// deterministic regardless of the machine's local timezone. Mirrors the
/// convention in `PuffleyTests/Tracking/Domain/TodayStateTests.swift`.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeCalendar()

private func makePlan(anchor: Double = 60, rate: Double = 0.10, floor: Int = 1,
                      anchorDate: Date = referenceDate) -> TaperPlan {
    TaperPlan(anchorValue: anchor, anchorDate: calendar.startOfDay(for: anchorDate),
              weeklyReductionRate: rate, floorTarget: floor)
}

final class DailyTargetTests: XCTestCase {

    // MARK: reflectionPrefill — named alias for curveTarget (integration gate #2)

    func testReflectionPrefillMatchesCurveTargetForEveryDay() {
        let plan = makePlan()
        for offset in 0..<30 {
            let day = calendar.date(byAdding: .day, value: offset, to: referenceDate)!
            XCTAssertEqual(
                TaperCurve.reflectionPrefill(for: day, plan: plan, calendar: calendar),
                TaperCurve.curveTarget(on: day, plan: plan, calendar: calendar)
            )
        }
    }

    // MARK: resolveTarget — rule 3

    func testResolveTargetFallsThroughToCurveWhenNoRecordExists() {
        let plan = makePlan()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
        XCTAssertEqual(
            TaperCurve.resolveTarget(on: tomorrow, plan: plan, records: [], calendar: calendar),
            TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)
        )
    }

    func testResolveTargetPrefersThePersistedRecordOverTheCurve() {
        let plan = makePlan()
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: referenceDate)!)
        let curveValue = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)
        let overrideValue = curveValue + 25
        let record = DailyTargetRecord(date: tomorrow, value: overrideValue, source: .reflectionOverride)

        XCTAssertEqual(TaperCurve.resolveTarget(on: tomorrow, plan: plan, records: [record], calendar: calendar),
                      overrideValue)
        XCTAssertNotEqual(overrideValue, curveValue, "the test is only meaningful if override and curve differ")
    }

    func testResolveTargetGroupsRecordsByCalendarDayNotExactTimestamp() {
        let plan = makePlan()
        let day = calendar.startOfDay(for: referenceDate)
        let record = DailyTargetRecord(date: day.addingTimeInterval(3600 * 5), value: 999, source: .curveMaterialised)

        XCTAssertEqual(TaperCurve.resolveTarget(on: day.addingTimeInterval(3600 * 20), plan: plan,
                                                records: [record], calendar: calendar), 999)
    }

    // MARK: withAnchor — B1

    func testWithAnchorReplacesValueAndDateOnlyRateAndFloorUnchanged() {
        let plan = makePlan(anchor: 60, rate: 0.10, floor: 3)
        let newDate = calendar.date(byAdding: .day, value: 40, to: referenceDate)!

        let updated = plan.withAnchor(value: 22, date: newDate)

        XCTAssertEqual(updated.anchorValue, 22)
        XCTAssertEqual(updated.anchorDate, newDate)
        XCTAssertEqual(updated.weeklyReductionRate, plan.weeklyReductionRate)
        XCTAssertEqual(updated.floorTarget, plan.floorTarget)
    }

    // MARK: median7 — odd / even / empty

    func testMedian7OddCountReturnsTheMiddleValue() {
        XCTAssertEqual(ReflectionMath.median7(dailyActuals: [5, 1, 9]), 5)
        XCTAssertEqual(ReflectionMath.median7(dailyActuals: [10, 2, 2, 2, 100, 3, 4]), 3)
    }

    func testMedian7EvenCountAveragesTheTwoMiddleValues() {
        XCTAssertEqual(ReflectionMath.median7(dailyActuals: [10, 20]), 15)
        XCTAssertEqual(ReflectionMath.median7(dailyActuals: [1, 2, 3, 4]), 2, "(2+3)/2 truncates to 2")
    }

    func testMedian7EmptyReturnsZero() {
        XCTAssertEqual(ReflectionMath.median7(dailyActuals: []), 0)
    }

    // MARK: shouldOfferReanchor

    func testShouldOfferReanchorTrueAtExactlyFiveOfSeven() {
        var window = Array(repeating: (actual: 3, target: 10), count: 2) // not exceeding
        window.append(contentsOf: Array(repeating: (actual: 20, target: 10), count: 5)) // exceeding
        XCTAssertTrue(ReflectionMath.shouldOfferReanchor(trailing7: window))
    }

    func testShouldOfferReanchorFalseAtFourOfSeven() {
        var window = Array(repeating: (actual: 3, target: 10), count: 3)
        window.append(contentsOf: Array(repeating: (actual: 20, target: 10), count: 4))
        XCTAssertFalse(ReflectionMath.shouldOfferReanchor(trailing7: window))
    }

    func testShouldOfferReanchorFalseWhenFewerThanSevenDaysSupplied() {
        // A new user with 3 days of history: even if all 3 exceed target,
        // 3 < 5, so the offer correctly never fires from a short history.
        let window = Array(repeating: (actual: 20, target: 10), count: 3)
        XCTAssertFalse(ReflectionMath.shouldOfferReanchor(trailing7: window))
    }

    // MARK: Trajectory criterion (integration gate #5) — 180-day confirm-every-day

    func testConfirmEveryDayFor180DaysMatchesTheCurveForAllNineCombinations() {
        let baselines = [20, 60, 200]
        let rates = [0.05, 0.10, 0.15]

        for baseline in baselines {
            for rate in rates {
                let plan = makePlan(anchor: Double(baseline), rate: rate, floor: 1)
                var records: [DailyTargetRecord] = []

                for dayOffset in 0...180 {
                    let day = calendar.date(byAdding: .day, value: dayOffset, to: referenceDate)!
                    // "Confirming the suggested target" every day is a no-op:
                    // Option A means no submission — of any value — writes the
                    // anchor, so simulating confirmation is exactly *not*
                    // writing an override record and letting resolveTarget
                    // fall through to the curve, materialised as it goes.
                    let value = TaperCurve.curveTarget(on: day, plan: plan, calendar: calendar)
                    records.append(DailyTargetRecord(date: calendar.startOfDay(for: day), value: value,
                                                      source: .curveMaterialised))
                }

                let day180 = calendar.date(byAdding: .day, value: 180, to: referenceDate)!
                XCTAssertEqual(
                    TaperCurve.resolveTarget(on: day180, plan: plan, records: records, calendar: calendar),
                    TaperCurve.curveTarget(on: day180, plan: plan, calendar: calendar),
                    "B=\(baseline) r=\(rate)"
                )

                let day0Target = TaperCurve.curveTarget(on: referenceDate, plan: plan, calendar: calendar)
                let day84 = calendar.date(byAdding: .day, value: 84, to: referenceDate)!
                let day84Target = TaperCurve.curveTarget(on: day84, plan: plan, calendar: calendar)
                XCTAssertLessThan(day84Target, day0Target, "B=\(baseline) r=\(rate): the target must actually go down")
            }
        }
    }

    // MARK: Rule 2 — an override applies to exactly one day

    func testOverrideOnOneDayDoesNotAffectTheDayAfter() {
        let plan = makePlan()
        let dPlus1 = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
        let dPlus2 = calendar.date(byAdding: .day, value: 2, to: referenceDate)!
        let overrideRecord = DailyTargetRecord(date: calendar.startOfDay(for: dPlus1), value: 999,
                                               source: .reflectionOverride)

        XCTAssertEqual(
            TaperCurve.resolveTarget(on: dPlus2, plan: plan, records: [overrideRecord], calendar: calendar),
            TaperCurve.curveTarget(on: dPlus2, plan: plan, calendar: calendar)
        )
    }
}
