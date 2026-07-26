import XCTest
@testable import Puffley

/// Replay → Learning. Proves a completed replay contributes validated evidence,
/// that a single replay never overfits into a stable pattern, that only the frozen
/// eligibility policy lets the plan move, and that a later contradiction weakens
/// confidence without oscillating the plan. Includes the end-to-end demo sequence.
final class ReplayLearningTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)
    private func at(day: Int) -> Date { base.addingTimeInterval(Double(day) * 86_400) }

    private func ep(day: Int, hour: Int = 17, outcome: String = "passed", id: UUID = UUID()) -> EpisodeSummary {
        EpisodeSummary(id: id, sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: hour,
                       source: "claude", interpretation: "Leaving work preceded a craving.",
                       proposedActionID: "startPreparedPause", accepted: true, outcome: outcome,
                       learningApplied: "", occurredAt: at(day: day))
    }
    private let replayIDs: Set<String> = ["r1", "r2", "r3"]

    // MARK: Validation

    func testUnsupportedReplayEventRejected() {
        let candidate = ReplayLearningCandidate(
            schemaVersion: ReplayLearning.schemaVersion, candidateType: "evidence", contextKey: "work",
            claim: "x", confidence: .low, supportingReplayEventIDs: ["ghost"], supportingEpisodeIDs: [],
            contradictingEvidenceIDs: [], unresolvedQuestion: nil, proposedTransition: "evidence",
            proposedPlanImpact: "none", noChangeReason: nil)
        XCTAssertEqual(ReplayLearning.validate(candidate, replayEventIDs: replayIDs, state: .empty),
                       .failure(.replayEventNotGrounded))
    }

    func testSingleEpisodeCannotClaimHighConfidence() {
        var state = PersonalRecoveryState.empty
        let e = ep(day: 0)
        state = RecoveryStateReducer.apply(.episodeRecorded(e), to: state)
        let overconfident = ReplayLearningCandidate(
            schemaVersion: ReplayLearning.schemaVersion, candidateType: "strengthen", contextKey: "work",
            claim: "x", confidence: .high, supportingReplayEventIDs: ["r1"], supportingEpisodeIDs: [e.id.uuidString],
            contradictingEvidenceIDs: [], unresolvedQuestion: nil, proposedTransition: "strengthen",
            proposedPlanImpact: "update", noChangeReason: nil)
        XCTAssertEqual(ReplayLearning.validate(overconfident, replayEventIDs: replayIDs, state: state),
                       .failure(.confidenceCeilingExceeded), "one replay is not a stable pattern")
    }

    // MARK: Loop behaviour

    @MainActor
    func testFirstReplayAddsEvidenceButChangesNothing() {
        let loop = RecoveryLoopState(store: InMemoryRecoveryStateStore())
        let out = loop.recordReplay(episode: ep(day: 0), replayEventIDs: replayIDs, now: at(day: 0))
        XCTAssertFalse(out.changed)
        XCTAssertEqual(out.whatChangesNext, "No change yet — we need more evidence.")
        // The episode (the evidence) is in the shared model.
        XCTAssertEqual(loop.currentState.recentEpisodes.filter { $0.placeLabel == "work" }.count, 1)
        XCTAssertTrue(loop.currentState.highRiskContexts.isEmpty, "no plan change on one replay")
    }

    @MainActor
    func testThresholdCrossingUpdatesPlanWithProvenance() {
        let loop = RecoveryLoopState(store: InMemoryRecoveryStateStore())
        _ = loop.recordReplay(episode: ep(day: 0), replayEventIDs: replayIDs, now: at(day: 0))   // evidence
        _ = loop.recordReplay(episode: ep(day: 0), replayEventIDs: replayIDs, now: at(day: 0))   // low-conf (same day)
        let out = loop.recordReplay(episode: ep(day: 1), replayEventIDs: replayIDs, now: at(day: 1)) // 3rd, 2nd day → crosses

        XCTAssertTrue(out.planUpdated)
        XCTAssertTrue(out.whatChangesNext.contains("preparation has been updated"))
        let ctx = loop.currentState.highRiskContexts.first { $0.placeLabel == "work" }
        XCTAssertNotNil(ctx)
        XCTAssertFalse(ctx!.supportingEvidenceIDs.isEmpty, "the change cites the exact evidence")
        XCTAssertNotNil(loop.currentState.planChangedAt)
    }

    @MainActor
    func testContradictionWeakensWithoutOscillatingThePlan() {
        let loop = RecoveryLoopState(store: InMemoryRecoveryStateStore())
        _ = loop.recordReplay(episode: ep(day: 0), replayEventIDs: replayIDs, now: at(day: 0))
        _ = loop.recordReplay(episode: ep(day: 0), replayEventIDs: replayIDs, now: at(day: 0))
        _ = loop.recordReplay(episode: ep(day: 1), replayEventIDs: replayIDs, now: at(day: 1)) // plan updated
        let windowBefore = loop.currentState.highRiskContexts.first { $0.placeLabel == "work" }?.startHour
        let hyp = loop.currentState.hypotheses.first { $0.statement.contains("work") }
        let confBefore = hyp?.confidence

        // A contradicting (lapse) replay a day later.
        let out = loop.recordReplay(episode: ep(day: 2, outcome: "vaped"), replayEventIDs: replayIDs, now: at(day: 2))

        XCTAssertFalse(out.planUpdated, "a contradiction must not flip the plan")
        let windowAfter = loop.currentState.highRiskContexts.first { $0.placeLabel == "work" }?.startHour
        XCTAssertEqual(windowAfter, windowBefore, "the plan window did not oscillate")
        let confAfter = loop.currentState.hypotheses.first { $0.statement.contains("work") }?.confidence
        XCTAssertTrue(confAfter! <= confBefore!, "confidence weakened")
        XCTAssertFalse(out.whatLearned.lowercased().contains("failure"), "non-punitive")
    }

    // MARK: Eligibility policy directly

    func testEligibilityRequiresDistinctDays() {
        var state = PersonalRecoveryState.empty
        // Three episodes, but all on ONE day → not eligible.
        for _ in 0..<3 { state = RecoveryStateReducer.apply(.episodeRecorded(ep(day: 0)), to: state) }
        let ids = state.recentEpisodes.map(\.id.uuidString)
        let ctx = HighRiskContext(placeLabel: "work", startHour: 16, endHour: 18, confidence: .high,
                                  supportingEvidenceIDs: ids)
        guard case .failure(let reason) = PlanUpdateEligibility.evaluate(context: ctx, state: state, now: at(day: 0)) else {
            return XCTFail("expected ineligible")
        }
        XCTAssertEqual(reason, .tooFewDistinctDays)
    }

    func testEligibilityRejectsStrongContradiction() {
        var state = PersonalRecoveryState.empty
        state = RecoveryStateReducer.apply(.episodeRecorded(ep(day: 0, outcome: "vaped")), to: state)
        state = RecoveryStateReducer.apply(.episodeRecorded(ep(day: 1, outcome: "vaped")), to: state)
        state = RecoveryStateReducer.apply(.episodeRecorded(ep(day: 2, outcome: "passed")), to: state)
        let ids = state.recentEpisodes.map(\.id.uuidString)
        let ctx = HighRiskContext(placeLabel: "work", startHour: 16, endHour: 18, confidence: .high,
                                  supportingEvidenceIDs: ids)
        guard case .failure(let reason) = PlanUpdateEligibility.evaluate(context: ctx, state: state, now: at(day: 2)) else {
            return XCTFail("expected ineligible")
        }
        XCTAssertEqual(reason, .strongContradiction)
    }
}
