import XCTest
@testable import Puffley

/// Counts writes rather than performing them, so tests can assert
/// `complete()` calls `save` exactly once (Option A: the anchor is written
/// exactly once, at onboarding completion).
private final class SpyOnboardingStore: OnboardingStore, @unchecked Sendable {
    private let inner = InMemoryOnboardingStore()
    private(set) var saveCallCount = 0
    private(set) var markCompleteCallCount = 0
    private(set) var lastSavedPlan: TaperPlan?

    func loadPlan() throws -> TaperPlan? { try inner.loadPlan() }

    func save(plan: TaperPlan, baseline: Int, pace: TaperPace) throws {
        saveCallCount += 1
        lastSavedPlan = plan
        try inner.save(plan: plan, baseline: baseline, pace: pace)
    }

    func loadIsComplete() throws -> Bool { try inner.loadIsComplete() }

    func markComplete() throws {
        markCompleteCallCount += 1
        try inner.markComplete()
    }

    func updatePlan(_ plan: TaperPlan) throws { try inner.updatePlan(plan) }
}

@MainActor
final class OnboardingStateTests: XCTestCase {

    // MARK: preview(...) — Agent A's dependency for every screen preview

    func testPreviewRequiresNoPersistence() {
        let state = OnboardingState.preview()
        XCTAssertEqual(state.step, .arrive)
        XCTAssertEqual(state.baselineText, "60")
        XCTAssertEqual(state.pace, .standard)
    }

    func testPreviewAcceptsOverrides() {
        let state = OnboardingState.preview(step: .plan, baseline: "120", pace: .faster)
        XCTAssertEqual(state.step, .plan)
        XCTAssertEqual(state.baselineText, "120")
        XCTAssertEqual(state.pace, .faster)
    }

    func testPreviewSeedsEphemeralSelections() {
        let state = OnboardingState.preview(
            step: .intent,
            contexts: [.mornings, .stress],
            motivations: [.control],
            intent: .cutDown
        )
        XCTAssertEqual(state.selectedContexts, [.mornings, .stress])
        XCTAssertEqual(state.selectedMotivations, [.control])
        XCTAssertEqual(state.selectedIntent, .cutDown)
    }

    // MARK: Navigation — the seven steps in flow order
    //
    // Order (OnboardingStep.allCases): arrive, intent, baseline, horizon,
    // relief, plan, firstPause. Only `baseline` gates advance (needs a valid
    // baseline); the default preview baseline "60" is valid so a full walk
    // proceeds.

    func testAdvanceWalksAllSevenStepsInOrder() {
        let state = OnboardingState.preview(step: .arrive) // baseline "60" is valid
        let expected: [OnboardingStep] = [
            .intent, .baseline, .horizon, .relief, .plan, .firstPause,
        ]
        XCTAssertEqual(state.step, .arrive)
        for step in expected {
            state.advance()
            XCTAssertEqual(state.step, step)
        }
        // Advancing past the last step is a no-op.
        state.advance()
        XCTAssertEqual(state.step, .firstPause)
    }

    func testCannotAdvancePastAnInvalidBaseline() {
        let state = OnboardingState.preview(step: .baseline, baseline: "")
        XCTAssertFalse(state.canAdvance)
        state.advance()
        XCTAssertEqual(state.step, .baseline, "should not have moved off an invalid baseline")
    }

    func testCanAdvanceOnceBaselineBecomesValid() {
        let state = OnboardingState.preview(step: .baseline, baseline: "")
        XCTAssertFalse(state.canAdvance)
        state.baselineText = "60"
        XCTAssertTrue(state.canAdvance)
        state.advance()
        XCTAssertEqual(state.step, .horizon)
    }

    /// Back is allowed only on the reversible head (`intent`, `baseline`); every
    /// framing/one-way step blocks it.
    func testCanGoBackBoundaries() {
        for blocked in [OnboardingStep.arrive, .horizon, .relief, .plan, .firstPause] {
            XCTAssertFalse(OnboardingState.preview(step: blocked).canGoBack, "\(blocked) must block back")
        }
        for allowed in [OnboardingStep.intent, .baseline] {
            XCTAssertTrue(OnboardingState.preview(step: allowed).canGoBack, "\(allowed) must allow back")
        }
    }

    func testGoBackWalksBackwardsThroughTheReversibleHead() {
        // The head (arrive ↔ intent ↔ baseline) is reversible; walk it backwards
        // from baseline to the arrive floor.
        let state = OnboardingState.preview(step: .baseline)
        state.goBack()
        XCTAssertEqual(state.step, .intent)
        state.goBack()
        XCTAssertEqual(state.step, .arrive)
        // goBack on arrive is a no-op.
        state.goBack()
        XCTAssertEqual(state.step, .arrive)
    }

    func testGoBackIsBlockedAtAOneWayReveal() {
        // The guided sequence from `horizon` onward is forward-only — a one-way
        // reveal swallows back navigation.
        for oneWay in [OnboardingStep.horizon, .relief, .plan] {
            let state = OnboardingState.preview(step: oneWay)
            state.goBack()
            XCTAssertEqual(state.step, oneWay, "\(oneWay) must swallow back navigation")
        }
    }

    // MARK: Estimate helper

    func testApplyEstimateHelperWritesProductIntoBaselineText() {
        let state = OnboardingState.preview()
        state.estimateTimesPerDay = 10
        state.estimatePuffsPerTime = 5
        state.applyEstimateHelper()
        XCTAssertEqual(state.baselineText, "50")
    }

    func testApplyEstimateHelperClampsExtremeInputs() {
        let state = OnboardingState.preview()
        state.estimateTimesPerDay = 50
        state.estimatePuffsPerTime = 50
        state.applyEstimateHelper()
        XCTAssertEqual(state.baselineText, "500")
    }

    // MARK: fourWeekPreview

    func testFourWeekPreviewUsesCurrentBaselineAndPace() {
        let state = OnboardingState.preview(baseline: "60", pace: .steady)
        XCTAssertEqual(state.fourWeekPreview, TaperCurve.fourWeekPreview(baseline: 60, pace: .steady))
    }

    func testFourWeekPreviewIsZeroWhenBaselineInvalid() {
        let state = OnboardingState.preview(baseline: "")
        XCTAssertEqual(state.fourWeekPreview, 0)
    }

    // MARK: Projection helpers (bad-news / good-news reveals)

    func testAnnualPuffsIsBaselineTimes365() {
        let state = OnboardingState.preview(baseline: "60")
        XCTAssertEqual(state.annualPuffs, 60 * 365)
    }

    func testAnnualPuffsIsZeroWhenBaselineInvalid() {
        XCTAssertEqual(OnboardingState.preview(baseline: "").annualPuffs, 0)
    }

    func testFourWeekTargetAliasesFourWeekPreview() {
        let state = OnboardingState.preview(baseline: "80", pace: .faster)
        XCTAssertEqual(state.fourWeekTarget, state.fourWeekPreview)
    }

    func testDailyReductionIsBaselineMinusTargetClampedAtZero() {
        let state = OnboardingState.preview(baseline: "60", pace: .steady)
        XCTAssertEqual(state.dailyReduction, max(0, 60 - state.fourWeekTarget))
        XCTAssertGreaterThanOrEqual(state.dailyReduction, 0)
        // Invalid baseline → safe zero.
        XCTAssertEqual(OnboardingState.preview(baseline: "").dailyReduction, 0)
    }

    // MARK: complete()

    func testCompleteThrowsOnInvalidBaseline() {
        let state = OnboardingState(store: InMemoryOnboardingStore())
        state.baselineText = ""
        XCTAssertThrowsError(try state.complete()) { error in
            XCTAssertEqual(error as? OnboardingStateError, .invalidBaseline)
        }
        XCTAssertFalse(state.isComplete)
    }

    func testCompletePersistsPlanAndSetsIsComplete() throws {
        let store = InMemoryOnboardingStore()
        let state = OnboardingState(store: store)
        state.baselineText = "60"
        state.pace = .gentle

        try state.complete()

        XCTAssertTrue(state.isComplete)
        let loaded = try store.loadPlan()
        XCTAssertEqual(loaded?.anchorValue, 60.0)
        XCTAssertEqual(loaded?.weeklyReductionRate, TaperPace.gentle.weeklyReductionRate)
        XCTAssertEqual(loaded?.floorTarget, 1)
    }

    func testCompleteWritesTheAnchorExactlyOnce() throws {
        let store = SpyOnboardingStore()
        let state = OnboardingState(store: store)
        state.baselineText = "60"

        try state.complete()

        XCTAssertEqual(store.saveCallCount, 1)
        XCTAssertEqual(store.markCompleteCallCount, 1)
    }

    /// `anchorValue` is stored in the continuous domain — it must be
    /// exactly `Double(baseline)`, never something that has passed through
    /// an integer-rounding step first.
    func testCompleteNeverRoundsAnchorValue() throws {
        let store = SpyOnboardingStore()
        let state = OnboardingState(store: store)
        state.baselineText = "137"

        try state.complete()

        XCTAssertEqual(store.lastSavedPlan?.anchorValue, 137.0)
        XCTAssertEqual(store.lastSavedPlan?.anchorValue.truncatingRemainder(dividingBy: 1), 0)
    }

    // MARK: Ephemeral narrative state is never handed to the store (contract §0)

    /// The context/motivation selections personalise copy only; `complete()`
    /// must persist the SAME `TaperPlan` regardless of what was selected.
    func testEphemeralSelectionsDoNotAffectThePersistedPlan() throws {
        let plain = SpyOnboardingStore()
        let plainState = OnboardingState(store: plain)
        plainState.baselineText = "72"
        plainState.pace = .steady
        try plainState.complete()

        let seeded = SpyOnboardingStore()
        let seededState = OnboardingState(store: seeded)
        seededState.baselineText = "72"
        seededState.pace = .steady
        seededState.selectedContexts = Set(UsageContext.allCases)
        seededState.selectedMotivations = Set(Motivation.allCases)
        try seededState.complete()

        XCTAssertEqual(plain.lastSavedPlan, seeded.lastSavedPlan,
                       "ephemeral context/motivation selections must not change the persisted plan")
        XCTAssertEqual(seeded.saveCallCount, 1)
    }
}
