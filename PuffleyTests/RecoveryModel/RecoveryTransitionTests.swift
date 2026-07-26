import XCTest
@testable import Puffley

/// The shared recovery state is the closed loop's single source of truth, so the
/// deterministic reducer + Claude-transition validator are pinned here: every
/// transition mutates as specified, Claude can never push an ungrounded or
/// unsafe change, insufficient evidence produces an explicit no-op, and replaying
/// the transition log reconstructs state (auditable + reversible).
final class RecoveryTransitionTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: Reducer

    func testHypothesisCreatedAndStrengthened() {
        var state = PersonalRecoveryState.empty
        let h = RecoveryHypothesis(statement: "Leaving work precedes a craving.",
                                   confidence: .low, supportingEvidenceIDs: ["ep1"])
        state = RecoveryStateReducer.apply(.hypothesisCreated(h), to: state)
        XCTAssertEqual(state.hypotheses.count, 1)

        state = RecoveryStateReducer.apply(.hypothesisStrengthened(id: h.id, evidenceIDs: ["ep2"]), to: state)
        XCTAssertEqual(state.hypotheses[0].confidence, .medium, "strengthen bumps confidence one notch")
        XCTAssertEqual(state.hypotheses[0].supportingEvidenceIDs, ["ep1", "ep2"], "evidence accrues, deduped")
    }

    func testWeakenAndRejectAndStrengthenClamp() {
        var state = PersonalRecoveryState.empty
        let h = RecoveryHypothesis(statement: "x", confidence: .high, supportingEvidenceIDs: [])
        state = RecoveryStateReducer.apply(.hypothesisCreated(h), to: state)
        state = RecoveryStateReducer.apply(.hypothesisStrengthened(id: h.id, evidenceIDs: []), to: state)
        XCTAssertEqual(state.hypotheses[0].confidence, .high, "strengthen clamps at high")
        state = RecoveryStateReducer.apply(.hypothesisWeakened(id: h.id), to: state)
        XCTAssertEqual(state.hypotheses[0].confidence, .medium)
        state = RecoveryStateReducer.apply(.hypothesisRejected(id: h.id), to: state)
        XCTAssertEqual(state.hypotheses[0].status, .rejected)
    }

    func testTriggerShiftUpsertsByPlace() {
        var state = PersonalRecoveryState.empty
        state = RecoveryStateReducer.apply(.triggerShiftDetected(
            HighRiskContext(placeLabel: "work", startHour: 17, endHour: 19,
                            confidence: .medium, supportingEvidenceIDs: ["ep1"])), to: state)
        state = RecoveryStateReducer.apply(.triggerShiftDetected(
            HighRiskContext(placeLabel: "work", startHour: 14, endHour: 16,
                            confidence: .high, supportingEvidenceIDs: ["ep2"])), to: state)
        XCTAssertEqual(state.highRiskContexts.count, 1, "a shift replaces the prior window for that place")
        XCTAssertEqual(state.highRiskContexts[0].startHour, 14)
    }

    func testNoChangeIsAnExplicitNoOp() {
        let state = PersonalRecoveryState.empty
        let (next, record) = RecoveryStateReducer.applied(
            .noChangeInsufficientEvidence(reason: "thin"), to: state, source: .engine, now: t0)
        XCTAssertEqual(next, state, "no-change must not mutate anything")
        XCTAssertFalse(record.changed)
        XCTAssertEqual(record.kind, "noChangeInsufficientEvidence")
    }

    func testProvenanceRecordCapturesSourceAndEvidence() {
        let (_, record) = RecoveryStateReducer.applied(
            .hypothesisStrengthened(id: UUID(), evidenceIDs: ["ep1", "ep2"]),
            to: .empty, source: .claude, now: t0)
        XCTAssertEqual(record.source, .claude)
        XCTAssertEqual(record.appliedAt, t0)
        XCTAssertEqual(record.evidenceIDs, ["ep1", "ep2"])
        XCTAssertTrue(record.changed)
    }

    // MARK: Event-sourced reconstruction (auditable + reversible)

    func testReplayingTransitionsReconstructsState() {
        let h = RecoveryHypothesis(statement: "x", confidence: .low, supportingEvidenceIDs: ["ep1"])
        let log: [RecoveryTransition] = [
            .hypothesisCreated(h),
            .hypothesisStrengthened(id: h.id, evidenceIDs: ["ep2"]),
            .learningQuestionCreated(LearningQuestion(question: "Was it stress or the walk past the shop?"))
        ]
        // Fold the log from empty.
        let rebuilt = log.reduce(PersonalRecoveryState.empty) { RecoveryStateReducer.apply($1, to: $0) }
        XCTAssertEqual(rebuilt.hypotheses[0].confidence, .medium)
        XCTAssertEqual(rebuilt.learningQuestions.count, 1)
        // Dropping the last transition yields the earlier state (reversibility).
        let earlier = log.dropLast().reduce(PersonalRecoveryState.empty) { RecoveryStateReducer.apply($1, to: $0) }
        XCTAssertTrue(earlier.learningQuestions.isEmpty)
    }

    // MARK: Claude proposal validation (Claude proposes; validator decides)

    private func proposal(kind: String, evidence: [String] = [], confidence: RecoveryConfidence = .medium,
                          allowsNoChange: Bool = true, payload: [String: String] = [:]) -> ClaudeTransitionProposal {
        ClaudeTransitionProposal(schemaVersion: PersonalRecoveryState.currentVersion,
                                 proposedTransitionKind: kind, evidenceReferences: evidence,
                                 confidence: confidence, provenance: "claude",
                                 uncertainty: "", allowsNoChange: allowsNoChange, payload: payload)
    }

    func testValidatorAcceptsGroundedHypothesis() {
        var state = PersonalRecoveryState.empty
        let ep = EpisodeSummary(sensedSignal: "leftSavedWorkRegion", source: "claude", interpretation: "…",
                                proposedActionID: "startPreparedPause", accepted: true, outcome: "passed",
                                learningApplied: "", occurredAt: t0)
        state = RecoveryStateReducer.apply(.episodeRecorded(ep), to: state)
        let p = proposal(kind: "hypothesisCreated", evidence: [ep.id.uuidString], confidence: .medium,
                         payload: ["statement": "Leaving work precedes a craving."])
        guard case .success(.hypothesisCreated(let h)) = RecoveryTransitionValidator.validate(p, against: state) else {
            return XCTFail("expected a grounded hypothesisCreated")
        }
        XCTAssertEqual(h.supportingEvidenceIDs, [ep.id.uuidString])
    }

    func testValidatorRejectsUngroundedEvidence() {
        let p = proposal(kind: "hypothesisCreated", evidence: ["fabricatedEpisode"],
                         payload: ["statement": "x"])
        XCTAssertEqual(RecoveryTransitionValidator.validate(p, against: .empty),
                       .failure(.evidenceNotGrounded))
    }

    func testValidatorRejectsUnsupportedSchema() {
        var p = proposal(kind: "hypothesisCreated", payload: ["statement": "x"])
        p = ClaudeTransitionProposal(schemaVersion: 999, proposedTransitionKind: p.proposedTransitionKind,
                                     evidenceReferences: p.evidenceReferences, confidence: p.confidence,
                                     provenance: p.provenance, uncertainty: p.uncertainty,
                                     allowsNoChange: p.allowsNoChange, payload: p.payload)
        XCTAssertEqual(RecoveryTransitionValidator.validate(p, against: .empty),
                       .failure(.unsupportedSchemaVersion))
    }

    func testValidatorRejectsUnknownKind() {
        XCTAssertEqual(RecoveryTransitionValidator.validate(proposal(kind: "deleteAllData"), against: .empty),
                       .failure(.unknownTransitionKind))
    }

    func testValidatorModifiesToNoChangeWhenConfidenceTooLow() {
        // Claude asks to strengthen but at low confidence, and allows no-change →
        // the validator returns an explicit no-op rather than a bad strengthen.
        var state = PersonalRecoveryState.empty
        let h = RecoveryHypothesis(statement: "x", confidence: .low, supportingEvidenceIDs: [])
        state = RecoveryStateReducer.apply(.hypothesisCreated(h), to: state)
        let p = proposal(kind: "hypothesisStrengthened", confidence: .low, allowsNoChange: true,
                         payload: ["hypothesisID": h.id.uuidString])
        guard case .success(.noChangeInsufficientEvidence) = RecoveryTransitionValidator.validate(p, against: state) else {
            return XCTFail("expected a modified no-change")
        }
    }

    func testValidatorRejectsStrengthenOfMissingHypothesis() {
        let p = proposal(kind: "hypothesisStrengthened", confidence: .high,
                         payload: ["hypothesisID": UUID().uuidString])
        XCTAssertEqual(RecoveryTransitionValidator.validate(p, against: .empty),
                       .failure(.targetNotFound))
    }
}
