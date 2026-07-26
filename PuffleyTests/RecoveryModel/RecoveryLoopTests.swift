import XCTest
@testable import Puffley

/// The closed loop's outcome→learn→update→persist path. Proves that a completed
/// episode updates the shared model (or explicitly doesn't), that the plan-
/// affecting learning lands where Preparation can read it, and that the state
/// round-trips through the store.
@MainActor
final class RecoveryLoopTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    private func episode(outcome: String, place: String = "work", hour: Int = 17, id: UUID = UUID()) -> EpisodeSummary {
        EpisodeSummary(id: id, sensedSignal: "leftSavedWorkRegion", placeLabel: place, localHour: hour,
                       source: "claude", interpretation: "Leaving \(place) preceded a craving.",
                       proposedActionID: "startPreparedPause", accepted: true, outcome: outcome,
                       learningApplied: "", occurredAt: t0)
    }

    // MARK: Learning

    func testPassedWithEnoughHistoryUpdatesModelAndPlan() {
        var state = PersonalRecoveryState.empty
        state.recentEpisodes.append(episode(outcome: "passed"))   // one prior "work" episode
        let result = RecoveryLearning.learn(from: episode(outcome: "passed"), state: state, now: t0)

        XCTAssertTrue(result.changed)
        XCTAssertTrue(result.transitions.contains { $0.kind == "hypothesisCreated" || $0.kind == "hypothesisStrengthened" })
        XCTAssertTrue(result.transitions.contains { $0.kind == "triggerShiftDetected" }, "plan-affecting window learned")
        XCTAssertTrue(result.transitions.contains { $0.kind == "planUpdated" })
        XCTAssertTrue(result.whatChangesNext.contains("pre-arm"), "the plan change is explained")
    }

    func testPassedWithInsufficientHistoryMakesNoChange() {
        let result = RecoveryLearning.learn(from: episode(outcome: "passed"), state: .empty, now: t0)
        XCTAssertFalse(result.changed)
        XCTAssertTrue(result.transitions.contains { $0.kind == "noChangeInsufficientEvidence" })
        XCTAssertEqual(result.whatChangesNext, "No change yet — we need more evidence.")
        // The episode is still recorded — the trace exists even with no change.
        XCTAssertTrue(result.transitions.contains { $0.kind == "episodeRecorded" })
    }

    func testLapseCreatesOneClarifyingQuestion() {
        var state = PersonalRecoveryState.empty
        state.recentEpisodes.append(episode(outcome: "passed"))
        let result = RecoveryLearning.learn(from: episode(outcome: "vaped"), state: state, now: t0)
        XCTAssertTrue(result.transitions.contains { $0.kind == "learningQuestionCreated" })
        XCTAssertTrue(result.whatChangesNext.lowercased().contains("question"))
        // Non-punitive framing.
        XCTAssertTrue(result.whatLearned.lowercased().contains("not a failure"))
    }

    // MARK: Persistence

    func testStateStoreRoundTrips() {
        let defaults = UserDefaults(suiteName: "recovery.test.\(UUID().uuidString)")!
        let store = UserDefaultsRecoveryStateStore(defaults: defaults)
        XCTAssertEqual(store.load(), .empty)

        var state = PersonalRecoveryState.empty
        state.hypotheses.append(RecoveryHypothesis(statement: "x", confidence: .medium, supportingEvidenceIDs: ["ep1"]))
        store.save(state)
        XCTAssertEqual(store.load().hypotheses.count, 1)

        store.clear()
        XCTAssertEqual(store.load(), .empty)
    }

    func testStoreFailsSafeOnVersionMismatch() {
        let defaults = UserDefaults(suiteName: "recovery.test.\(UUID().uuidString)")!
        let store = UserDefaultsRecoveryStateStore(defaults: defaults)
        var future = PersonalRecoveryState.empty
        future.version = 999
        store.save(future)
        XCTAssertEqual(store.load(), .empty, "an incompatible schema resets rather than mis-reads")
    }

    // MARK: End-to-end loop closure

    func testRecordEpisodePersistsLearningAndExposesOutcome() {
        var seed = PersonalRecoveryState.empty
        seed.recentEpisodes.append(episode(outcome: "passed"))
        let store = InMemoryRecoveryStateStore(seed: seed)
        let loop = RecoveryLoopState(store: store)

        let outcome = loop.recordEpisode(episode(outcome: "passed"), now: t0)
        XCTAssertTrue(outcome.changed)

        // The shared model now holds the plan-affecting high-risk context...
        let persisted = store.load()
        XCTAssertTrue(persisted.highRiskContexts.contains { $0.placeLabel == "work" },
                      "learning that Preparation reads is persisted in the shared model")
        XCTAssertTrue(persisted.hypotheses.contains { $0.statement.contains("work") })
        // ...and both episodes are in the trace.
        XCTAssertEqual(persisted.recentEpisodes.filter { $0.placeLabel == "work" }.count, 2)
    }

    func testDemoChangedClosesTheLoop() {
        XCTAssertEqual(RecoveryLoopState.demo(changed: true, now: t0).lastOutcome?.changed, true)
        XCTAssertEqual(RecoveryLoopState.demo(changed: false, now: t0).lastOutcome?.changed, false)
    }
}
