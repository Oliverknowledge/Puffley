import XCTest
@testable import Puffley

/// The loop closing: numbers a clinician stated in a consultation become the taper the
/// patient's app runs on.
///
/// The property that makes this safe is **defaults, not imposition**. A plan pre-fills
/// onboarding; the patient confirms or changes what they see; and `complete()` still
/// builds the `TaperPlan` from whatever they agreed to. The clinician's numbers are
/// never written to the taper behind their back.
@MainActor
final class ClinicianPlanReachesThePatientTests: XCTestCase {

    // MARK: - With no plan, nothing changes

    /// The guarantee for every standalone user: onboarding is exactly what it was.
    func testWithoutAPlanOnboardingIsUntouched() {
        let state = OnboardingState(store: InMemoryOnboardingStore())
        XCTAssertNil(state.prefill)
        XCTAssertEqual(state.baselineText, "")
        XCTAssertEqual(state.pace, .standard)
    }

    /// A plan that carries no numbers is not a taper, so it pre-fills nothing.
    func testAPlanWithNoTaperPreFillsNothing() {
        let state = OnboardingState(store: InMemoryOnboardingStore(), continuityPlan: plan(taper: nil))
        XCTAssertNil(state.prefill)
        XCTAssertEqual(state.baselineText, "")
    }

    // MARK: - With a plan, the numbers arrive

    func testAPlanPreFillsTheBaselineAndItsQuote() {
        let state = OnboardingState(store: InMemoryOnboardingStore(), continuityPlan: plan(taper: taper()))
        let prefill = state.prefill

        XCTAssertEqual(state.baselineText, "15", "the field opens with the clinician's number")
        XCTAssertEqual(prefill?.baseline, 15)
        XCTAssertEqual(prefill?.baselineSource, "I am on about 15 at the moment",
                       "and the words it came from, so the patient can check it")
        XCTAssertEqual(prefill?.clinician, "Dr Chen")
        XCTAssertEqual(prefill?.target, 5)
    }

    func testAPlanPreFillsThePace() {
        let state = OnboardingState(store: InMemoryOnboardingStore(),
                                    continuityPlan: plan(taper: taper(percent: 15)))
        XCTAssertEqual(state.pace, .faster)
        XCTAssertEqual(state.prefill?.pace, .faster)
    }

    /// A plan whose clinician set no rate leaves the app's own default in place.
    func testAPlanWithNoRateLeavesTheDefaultPace() {
        let state = OnboardingState(store: InMemoryOnboardingStore(),
                                    continuityPlan: plan(taper: taper(percent: nil)))
        XCTAssertEqual(state.pace, .standard)
        XCTAssertNil(state.prefill?.pace)
        XCTAssertNotNil(state.prefill, "the baseline still pre-fills")
    }

    /// A rate the app cannot express is not rounded to a neighbour — that would run a
    /// curve the clinician did not choose.
    func testARateTheAppCannotRunIsIgnoredRatherThanRounded() {
        let state = OnboardingState(store: InMemoryOnboardingStore(),
                                    continuityPlan: plan(taper: taper(percent: 7)))
        XCTAssertNil(state.prefill?.pace)
        XCTAssertEqual(state.pace, .standard)
    }

    // MARK: - The patient still decides

    /// **The consent property.** The plan supplies the number; the person confirms it;
    /// and what they confirmed is what gets persisted.
    func testTheConfirmedNumbersAreWhatBecomeThePlan() throws {
        let store = InMemoryOnboardingStore()
        let state = OnboardingState(store: store, continuityPlan: plan(taper: taper()))

        try state.complete()

        let saved = try XCTUnwrap(store.loadPlan())
        XCTAssertEqual(saved.anchorValue, 15, accuracy: 0.001)
        XCTAssertEqual(saved.weeklyReductionRate, TaperPace.steady.weeklyReductionRate, accuracy: 0.001)
    }

    /// A patient who disagrees wins. Nothing about a plan makes their own answer
    /// unavailable.
    func testAPatientEditOverridesTheClinician() throws {
        let store = InMemoryOnboardingStore()
        let state = OnboardingState(store: store, continuityPlan: plan(taper: taper()))

        state.baselineText = "22"
        state.pace = .gentle
        try state.complete()

        let saved = try XCTUnwrap(store.loadPlan())
        XCTAssertEqual(saved.anchorValue, 22, accuracy: 0.001)
        XCTAssertEqual(saved.weeklyReductionRate, TaperPace.gentle.weeklyReductionRate, accuracy: 0.001)
    }

    // MARK: - The goal

    /// Only an explicit zero target with a date establishes a quit-by goal. Everything
    /// else is gradual reduction — inferring "quit" from a sentence is what this
    /// deliberately does not do.
    func testTheGoalIsOnlyQuitByDateWhenBothWereStated() {
        let quitting = plan(taper: taper(target: 0), reviewDate: Date().addingTimeInterval(28 * 86_400))
        XCTAssertEqual(RecoveryGoalDerivation.goal(from: quitting).mode, .zeroByDate)
        XCTAssertNotNil(RecoveryGoalDerivation.goal(from: quitting).targetDate)

        XCTAssertEqual(RecoveryGoalDerivation.goal(from: plan(taper: taper(target: 5))).mode,
                       .gradualReduction, "a target of five is not quitting")
        XCTAssertEqual(RecoveryGoalDerivation.goal(from: plan(taper: taper(target: 0), reviewDate: nil)).mode,
                       .gradualReduction, "zero with no date is not a quit-by date")
        XCTAssertEqual(RecoveryGoalDerivation.goal(from: plan(taper: nil)).mode, .gradualReduction)
    }

    // MARK: - Helpers

    private func taper(target: Int? = 5, percent: Int? = 10) -> ContinuityPlan.Taper {
        .init(currentPerDay: .init(value: 15, source: "I am on about 15 at the moment"),
              targetPerDay: target.map { .init(value: $0, source: "get down to under five a day") },
              weeklyReductionPercent: percent)
    }

    private func plan(taper: ContinuityPlan.Taper?,
                      reviewDate: Date? = Date().addingTimeInterval(28 * 86_400)) -> ContinuityPlan {
        ContinuityPlan(
            schemaVersion: taper == nil ? 1 : 2,
            planId: "plan-test-1",
            issuedAt: Date().addingTimeInterval(-86_400),
            clinician: .init(displayName: "Dr Chen"),
            patientFirstName: "Sam",
            goal: .init(text: "Cut down to five a day", source: "Let's aim for about five a day."),
            reviewDate: reviewDate,
            confidence: .init(overall: .high),
            taper: taper)
    }
}
