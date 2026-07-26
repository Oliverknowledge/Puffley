import XCTest
@testable import Puffley

/// The M5 product invariant, tested exhaustively (craving-recommendation contract
/// §4, §13): counting from the first `.running`, EVERY reachable journey reaches
/// `.closed` within **≤ 3 interactions** (an interaction = an outcome choice or a
/// final-support choice), `escalationStep` never exceeds 2, and no path loops
/// back into a decision.
///
/// The machine is small and fully deterministic offline, so this drives every
/// branch by construction rather than sampling: the outcome node has three
/// choices (passed / vaped / still), reachable at escalation step 0 and step 1,
/// and the final-support node has three choices. Enumerating those gives the
/// complete set of leaf journeys.
@MainActor
final class CravingMachineInvariantTests: XCTestCase {

    private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400)

    private func freshState() -> CravingState {
        CravingState(store: InMemoryCravingStore(), notifications: NoopNotificationScheduler(),
                     clock: { self.referenceDate })
    }

    /// The terminal outcome buttons and the two escalating "still craving" hops.
    private enum OutcomeChoice: CaseIterable { case passed, vaped, still }
    private enum FinalChoice: CaseIterable { case askFriend, justClose } // talkItThrough covered separately (async)

    private func applyOutcome(_ choice: OutcomeChoice, to state: CravingState) {
        switch choice {
        case .passed: state.recordPassed()
        case .vaped: state.recordVaped()
        case .still: state.stillCraving()
        }
    }

    private func applyFinal(_ choice: FinalChoice, to state: CravingState) {
        switch choice {
        case .askFriend: state.chooseAskAFriend()
        case .justClose: state.chooseJustClose()
        }
    }

    /// Runs a run round from a `.recommendation`/`.escalation` phase through to
    /// the `.outcome` prompt, the way the views do.
    private func runARound(_ state: CravingState) {
        XCTAssertTrue(state.phase == .recommendation || state.phase == .escalation)
        state.startRecommended()
        XCTAssertEqual(state.phase, .running)
        state.finishRunningRound()
        XCTAssertEqual(state.phase, .outcome)
    }

    /// Enumerate every leaf journey: {step-0 outcome} × (if still) {step-1
    /// outcome} × (if still) {final choice}. Assert the invariant on each.
    func testEveryReachableJourneyTerminatesInClosedWithinThreeInteractions() {
        for step0 in OutcomeChoice.allCases {
            for step1 in OutcomeChoice.allCases {
                for final in FinalChoice.allCases {
                    let state = freshState()

                    // Step 0.
                    runARound(state)
                    applyOutcome(step0, to: state)
                    assertNeverExceedsCap(state)
                    if step0 != .still { assertClosedTerminal(state); continue }

                    // Escalated to step 1.
                    XCTAssertEqual(state.phase, .escalation)
                    XCTAssertEqual(state.escalationStep, 1)
                    runARound(state)
                    applyOutcome(step1, to: state)
                    assertNeverExceedsCap(state)
                    if step1 != .still { assertClosedTerminal(state); continue }

                    // Two still-cravings ⇒ final support, never a third run.
                    XCTAssertEqual(state.phase, .finalSupport)
                    XCTAssertEqual(state.escalationStep, 2)
                    applyFinal(final, to: state)
                    assertClosedTerminal(state)
                }
            }
        }
    }

    /// The Talk-it-through final choice reaches `.closed` too (through the async
    /// composed line), and its Close does not add an interaction.
    func testTalkItThroughFinalChoiceAlsoTerminatesWithinTheCap() async {
        let state = freshState()
        runARound(state); state.stillCraving()
        runARound(state); state.stillCraving()
        XCTAssertEqual(state.phase, .finalSupport)

        state.chooseTalkItThrough()
        XCTAssertEqual(state.phase, .talkItThrough)
        XCTAssertEqual(state.interactionCount, 3)

        // Wait for the offline fixture line, then close.
        let deadline = Date().addingTimeInterval(2)
        while state.talkItThroughLine == nil && Date() < deadline { await Task.yield() }
        state.closeTalkItThrough()

        assertClosedTerminal(state)
        XCTAssertEqual(state.interactionCount, 3, "the Close after Talk it through is not an interaction")
    }

    /// `stillCraving()` can never push `escalationStep` past 2, and once at the
    /// cap there is no outcome node to re-enter — a redundant call is inert.
    func testStillCravingIsInertOnceAtTheCap() {
        let state = freshState()
        runARound(state); state.stillCraving()
        runARound(state); state.stillCraving()
        XCTAssertEqual(state.phase, .finalSupport)
        let interactionsAtCap = state.interactionCount

        state.stillCraving() // not a valid action from final support
        XCTAssertEqual(state.escalationStep, 2)
        XCTAssertEqual(state.phase, .finalSupport)
        XCTAssertEqual(state.interactionCount, interactionsAtCap, "no phantom interaction past the cap")
    }

    // MARK: - shared assertions

    private func assertNeverExceedsCap(_ state: CravingState) {
        XCTAssertLessThanOrEqual(state.escalationStep, 2, "escalationStep must never exceed 2")
        XCTAssertLessThanOrEqual(state.interactionCount, 3, "no journey exceeds 3 interactions")
    }

    private func assertClosedTerminal(_ state: CravingState) {
        XCTAssertEqual(state.phase, .closed, "every path terminates in .closed")
        XCTAssertLessThanOrEqual(state.interactionCount, 3)
        XCTAssertLessThanOrEqual(state.escalationStep, 2)
        // A decision is never reachable from the terminal close.
        XCTAssertFalse(state.isFinished, "closed is a shown screen; dismissal is the user's separate action")
    }
}
