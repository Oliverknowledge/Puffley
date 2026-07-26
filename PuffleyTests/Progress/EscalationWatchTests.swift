import XCTest
@testable import Puffley

/// The one escalation rule Puffley acts on: three difficult days in a row → suggest
/// booking a review.
///
/// Everything else a plan can carry as an escalation is displayed and does nothing.
/// This one is implemented because its condition is something the app genuinely knows
/// from what it already records — and because implementing it badly, by half-parsing a
/// clinician's sentence, would be worse than leaving it as text.
final class EscalationWatchTests: XCTestCase {

    // MARK: - Counting a run

    func testThreeDifficultDaysInARowIsARun() {
        XCTAssertEqual(EscalationWatch.consecutiveDifficultDays(
            [day(over: false), day(over: true), day(over: true), day(over: true)]), 3)
    }

    /// The run must be current. Three hard days last month followed by a good week is
    /// not a reason to book an appointment today.
    func testARunOnlyCountsIfItReachesTheMostRecentDay() {
        XCTAssertEqual(EscalationWatch.consecutiveDifficultDays(
            [day(over: true), day(over: true), day(over: true), day(over: false)]), 0)
    }

    /// **A gap is not a good day.** A day with nothing logged is a day Puffley knows
    /// nothing about; counting it either way would be inventing data.
    func testAnUnloggedDayBreaksTheRun() {
        XCTAssertEqual(EscalationWatch.consecutiveDifficultDays(
            [day(over: true), day(over: true), gap(), day(over: true)]), 1)
    }

    func testNoDaysIsNoRun() {
        XCTAssertEqual(EscalationWatch.consecutiveDifficultDays([]), 0)
    }

    // MARK: - Suggesting

    func testTheSuggestionFiresOnThreeDifficultDaysWithAMatchingRule() {
        XCTAssertTrue(EscalationWatch.shouldSuggestReview(
            days: [day(over: true), day(over: true), day(over: true)],
            plan: plan(action: .bookAppointment)))
    }

    func testTwoDifficultDaysIsNotEnough() {
        XCTAssertFalse(EscalationWatch.shouldSuggestReview(
            days: [day(over: true), day(over: true)],
            plan: plan(action: .bookAppointment)))
    }

    /// With no plan there is no clinician to go back to, so there is nothing to suggest.
    func testNothingIsSuggestedWithoutAPlan() {
        XCTAssertFalse(EscalationWatch.shouldSuggestReview(
            days: [day(over: true), day(over: true), day(over: true)], plan: nil))
    }

    /// A plan whose clinician asked for something else — get in touch, seek support —
    /// does not get an appointment suggestion put in their mouth.
    func testAPlanWithADifferentEscalationDoesNotSuggestBooking() {
        XCTAssertFalse(EscalationWatch.shouldSuggestReview(
            days: [day(over: true), day(over: true), day(over: true)],
            plan: plan(action: .seekSupport)))
    }

    /// The card quotes the clinician's own condition rather than paraphrasing it.
    func testTheConditionIsTheCliniciansOwnWords() {
        XCTAssertEqual(EscalationWatch.condition(in: plan(action: .bookAppointment)),
                       "If you have three difficult days in a row")
        XCTAssertNil(EscalationWatch.condition(in: plan(action: .seekSupport)))
        XCTAssertNil(EscalationWatch.condition(in: nil))
    }

    // MARK: - Helpers

    private var dayCounter = 0

    /// A logged day, over or under target. `isUnderTarget` is derived, so the counts
    /// are set to produce it rather than asserted directly.
    private func day(over: Bool) -> ProgressDay {
        dayCounter += 1
        let date = Calendar.current.date(byAdding: .day, value: dayCounter, to: Date())!
        let start = Calendar.current.startOfDay(for: date)
        return ProgressDay(id: start, date: start, hasAnyEntries: true,
                           actual: over ? 12 : 4, target: 10, containsEstimates: false)
    }

    private func gap() -> ProgressDay {
        dayCounter += 1
        let date = Calendar.current.date(byAdding: .day, value: dayCounter, to: Date())!
        let start = Calendar.current.startOfDay(for: date)
        return ProgressDay(id: start, date: start, hasAnyEntries: false,
                           actual: 0, target: 10, containsEstimates: false)
    }

    private func plan(action: ContinuityPlan.EscalationRule.Action) -> ContinuityPlan {
        ContinuityPlan(
            planId: "plan-test-1",
            issuedAt: Date().addingTimeInterval(-86_400),
            clinician: .init(displayName: "Dr Chen"),
            patientFirstName: "Sam",
            goal: .init(text: "Cut down to five a day", source: "Let's aim for about five a day."),
            escalationRules: [.init(condition: "If you have three difficult days in a row",
                                    action: action,
                                    source: "three bad days together, book in")],
            confidence: .init(overall: .high))
    }
}
