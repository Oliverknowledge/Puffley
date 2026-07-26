import XCTest
@testable import Puffley

/// The Recovery Strategy layer: Claude proposes a structured transition; the EXISTING
/// deterministic validator + reducer dispose of it. These lock the packet-building
/// and the apply seam (the validator itself is tested separately).
final class StrategyReviewTests: XCTestCase {

    private func state() -> PersonalRecoveryState {
        var s = PersonalRecoveryState.empty
        s.recentEpisodes = (1...4).map { i in
            EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17,
                           source: "claude", interpretation: "", proposedActionID: "startPreparedPause",
                           accepted: true, outcome: i == 4 ? "passed" : "vaped", learningApplied: "",
                           occurredAt: Date().addingTimeInterval(Double(-i) * 86_400), descriptor: "stress")
        }
        return s
    }

    func testPacketReducesEpisodesToGroundedEvidence() {
        let s = state()
        let packet = StrategyReview.packet(from: s)
        XCTAssertEqual(packet.schemaVersion, PersonalRecoveryState.currentVersion)
        XCTAssertEqual(packet.evidence.count, 4)
        // Every packet evidence id is a real episode id the validator will accept.
        XCTAssertTrue(Set(packet.evidence.map(\.id)).isSubset(of: s.knownEvidenceIDs))
    }

    func testApplyGroundedTriggerShiftChangesStrategy() {
        let s = state()
        let ids = Array(s.knownEvidenceIDs.prefix(3))
        let proposal = ClaudeTransitionProposal(
            schemaVersion: PersonalRecoveryState.currentVersion,
            proposedTransitionKind: "triggerShiftDetected", evidenceReferences: ids,
            confidence: .medium, provenance: "Late-afternoon work episodes were followed by vaping.",
            uncertainty: "Unsure about other hours.", allowsNoChange: true,
            payload: ["placeLabel": "work", "startHour": "15", "endHour": "18"])
        guard case .success(let (newState, result)) = StrategyReview.apply(proposal, to: s) else {
            return XCTFail("expected success")
        }
        XCTAssertTrue(result.changed)
        XCTAssertEqual(newState.highRiskContexts.first?.placeLabel, "work")
    }

    func testApplyNoChangeIsHonestlyNoChange() {
        let proposal = ClaudeTransitionProposal(
            schemaVersion: PersonalRecoveryState.currentVersion,
            proposedTransitionKind: "noChangeInsufficientEvidence", evidenceReferences: [],
            confidence: .low, provenance: "Recent days looked familiar.",
            uncertainty: "Still watching.", allowsNoChange: true, payload: ["reason": "not enough new evidence"])
        guard case .success(let (_, result)) = StrategyReview.apply(proposal, to: state()) else {
            return XCTFail("expected success")
        }
        XCTAssertFalse(result.changed)
    }

    func testApplyRejectsUngroundedEvidence() {
        let proposal = ClaudeTransitionProposal(
            schemaVersion: PersonalRecoveryState.currentVersion,
            proposedTransitionKind: "triggerShiftDetected", evidenceReferences: ["not-a-real-id"],
            confidence: .medium, provenance: "x", uncertainty: "y", allowsNoChange: true,
            payload: ["placeLabel": "work", "startHour": "15", "endHour": "18"])
        guard case .failure(.evidenceNotGrounded) = StrategyReview.apply(proposal, to: state()) else {
            return XCTFail("expected evidenceNotGrounded")
        }
    }
}
