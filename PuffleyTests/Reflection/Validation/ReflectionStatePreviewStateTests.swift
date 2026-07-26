import XCTest
@testable import Puffley

/// Assert `ReflectionState.preview(...)`'s three named states — normal,
/// offer, already-reflected — render the state each screen depends on.
/// `ReflectionView` (`Puffley/Features/Reflection/Views/ReflectionView.swift`)
/// branches on exactly these flags: the stats row + tomorrow control show
/// unless `alreadyReflectedToday`; `ReanchorOfferCard` shows iff
/// `reanchorOffer != nil`. Wrong preview state here would mean every one of
/// `ReflectionOverflowRegressionTests`' variants below is silently testing
/// the wrong screen.
@MainActor
final class ReflectionStatePreviewStateTests: XCTestCase {

    func testNormalStateHasNoOfferAndIsNotAlreadyReflected() {
        let state = ReflectionState.preview()
        XCTAssertNil(state.reanchorOffer)
        XCTAssertFalse(state.alreadyReflectedToday)
    }

    func testOfferStateSurfacesTheOfferAndIsNotAlreadyReflected() {
        let state = ReflectionState.preview(offer: true)
        XCTAssertNotNil(state.reanchorOffer)
        XCTAssertFalse(state.alreadyReflectedToday)
    }

    func testAlreadyReflectedStateSetsTheFlagAndNeverAlsoShowsTheOffer() {
        let state = ReflectionState.preview(alreadyReflected: true)
        XCTAssertTrue(state.alreadyReflectedToday)
        XCTAssertNil(state.reanchorOffer, "the terminal already-reflected state must never also carry an offer")
    }

    func testDefaultPreviewValuesMatchTheStatedTodayCountAndTarget() {
        let state = ReflectionState.preview(todayCount: 8, todayTarget: 12)
        XCTAssertEqual(state.todayCount, 8)
        XCTAssertEqual(state.todayTarget, 12)
        XCTAssertFalse(state.todayContainsEstimates)
    }

    /// Reproduces `ReflectionState.preview(...)`'s own plan construction
    /// (`ReflectionState.swift`) rather than asserting a guessed literal, so
    /// this actually exercises rule 6 (prefill is the curve, never today's
    /// actual) on the preview factory itself.
    func testTomorrowTargetPrefillsFromTheCurveNotTodaysActualCount() {
        let todayTarget = 12
        let state = ReflectionState.preview(todayCount: 8, todayTarget: todayTarget)

        let calendar = Calendar.current
        let plan = TaperPlan(anchorValue: Double(todayTarget),
                             anchorDate: calendar.startOfDay(for: Date()),
                             weeklyReductionRate: TaperPace.standard.weeklyReductionRate, floorTarget: 1)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date())!
        let expected = TaperCurve.reflectionPrefill(for: tomorrow, plan: plan, calendar: calendar)

        XCTAssertEqual(state.tomorrowTarget, expected)
        XCTAssertNotEqual(state.tomorrowTarget, 8, "must never prefill from today's actual count")
    }
}
