import XCTest
@testable import Puffley

/// A stub understanding provider that returns a fixed high-confidence trigger without
/// touching the network, so the craving flow can be driven deterministically.
private struct StubUnderstanding: UnderstandingProvider {
    let trigger: CravingTrigger
    func understand(text: String, context: UnderstandingContext) async -> UnderstandingResult {
        UnderstandingResult(message: "ok", trigger: trigger, confidence: .high, source: .claude, safetyFlag: .none)
    }
}

/// The bridge from a closed craving to a replay (craving-replay §2/§5). Proves the raw
/// words are held ONLY in memory and dropped on finish (P-R6), the "I vaped" path stays
/// usable, and the prepared-action handoff routes to the Engine path.
@MainActor
final class CravingStateReplayTests: XCTestCase {

    private func makeState(store: CravingStore = InMemoryCravingStore(),
                           trigger: CravingTrigger = .work,
                           canPrepare: Bool = false, onPrepare: @escaping () -> Void = {}) -> CravingState {
        CravingState(store: store, notifications: NoopNotificationScheduler(),
                     onPrepareForTomorrow: onPrepare,
                     canPrepareForTomorrow: { canPrepare },
                     understandingProvider: StubUnderstanding(trigger: trigger))
    }

    private func settle() async { await Task.yield(); try? await Task.sleep(nanoseconds: 50_000_000) }

    /// Drive a flow to `.closed` with the given outcome, submitting words first.
    private func runToClose(_ state: CravingState, words: String, vaped: Bool) async {
        state.submitUnderstanding(words)
        await settle()
        state.start(kind: .hold)
        state.finishRunningRound()
        if vaped { state.recordVaped() } else { state.recordPassed() }
    }

    func testRawWordsAreEphemeralAndDroppedOnFinish() async {
        let store = InMemoryCravingStore()
        let state = makeState(store: store)
        await runToClose(state, words: "  finished work, one won't matter  ", vaped: false)

        XCTAssertTrue(state.canReplay)
        XCTAssertEqual(state.replayInput?.rawText, "finished work, one won't matter", "words held in memory for the replay")

        // The PERSISTED craving carries only the structured trigger — the `Craving`
        // model has no text field, so raw words are structurally never persisted.
        let persisted = try? store.all()
        XCTAssertEqual(persisted?.count, 1)
        XCTAssertEqual(persisted?.first?.triggerCategory, .work)

        state.finish()
        XCTAssertNil(state.replayInput?.rawText, "finishing the flow drops the words")
    }

    func testDismissWithoutOutcomeDropsWords() async {
        let state = makeState()
        state.submitUnderstanding("finished work")
        await settle()
        state.start(kind: .hold)
        state.dismissWithoutOutcome()
        XCTAssertNil(state.replayInput?.rawText)
    }

    func testVapedPathProducesUsableCompassionateReplay() async throws {
        let state = makeState()
        await runToClose(state, words: "everyone was vaping, told myself just one", vaped: true)
        let input = try XCTUnwrap(state.replayInput)
        XCTAssertEqual(input.craving.outcome, .gaveIn)

        let replay = OnDeviceReplayBuilder.build(craving: input.craving, tinyActions: input.tinyActions)
        XCTAssertTrue(replay.isSufficient, "a lapse still reconstructs")
        let outcome = replay.events.first { $0.kind == .outcome }
        XCTAssertNotNil(outcome)
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: outcome!.text), "lapse copy is non-shaming")
    }

    func testMakeReplayStateHandsOffToEnginePreparePath() async throws {
        var called = false
        let state = makeState(canPrepare: true, onPrepare: { called = true })
        await runToClose(state, words: "finished work", vaped: false)
        let replayState = try XCTUnwrap(state.makeReplayState())
        replayState.prepareEarlier()
        XCTAssertTrue(called, "Replay's earlier-point action routes to the Engine prepare closure")
        XCTAssertEqual(replayState.prepareOutcome, .scheduled)
    }

    func testStructuredOnlyReplayWhenNoWords() async throws {
        let state = makeState()
        // No understanding submitted → no words.
        state.start(kind: .hold)
        state.finishRunningRound()
        state.recordPassed()
        XCTAssertNil(state.replayInput?.rawText)
        let replay = OnDeviceReplayBuilder.build(craving: try XCTUnwrap(state.replayInput?.craving))
        XCTAssertTrue(replay.events.allSatisfy { $0.source == .appRecorded }, "no words → structured-only")
    }
}
