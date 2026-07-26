import XCTest
@testable import Puffley

/// Covers the live Leaving-Work loop's new pure logic: the on-device context
/// builder (privacy reduction + clustering), the enriched proposal contract's
/// three-way outcome (action / reasoned no-action / rejection), and decoding the
/// server's `/v1/agent` JSON shape. The network + Core Location edges are exercised
/// on the simulator; these lock the deterministic seams.
final class AgentLiveLoopTests: XCTestCase {

    // MARK: - AgentContextBuilder

    private func state(now: Date) -> PersonalRecoveryState {
        var s = PersonalRecoveryState.empty
        func ep(daysAgo: Int, hour: Int, descriptor: String, outcome: String) -> EpisodeSummary {
            EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: hour,
                           source: "claude", interpretation: "", proposedActionID: "startPreparedPause",
                           accepted: true, outcome: outcome, learningApplied: "",
                           occurredAt: now.addingTimeInterval(Double(-daysAgo) * 86_400), descriptor: descriptor)
        }
        s.recentEpisodes = [
            ep(daysAgo: 1, hour: 17, descriptor: "mentalExhaustion", outcome: "vaped"),
            ep(daysAgo: 3, hour: 17, descriptor: "mentalExhaustion", outcome: "passed"),
            ep(daysAgo: 6, hour: 19, descriptor: "socialPressure", outcome: "passed"),
            // A different place — must be excluded from the work context.
            ep(daysAgo: 2, hour: 12, descriptor: "boredom", outcome: "vaped"),
        ]
        s.recentEpisodes[3].placeLabel = "home"
        return s
    }

    func testContextBuilderReducesToWorkClusterOnly() {
        let now = Date()
        let (ctx, evidence) = AgentContextBuilder.build(
            signal: .leftSavedWorkRegion, placeLabel: "work", preparation: .prepared,
            preparedMinutes: 5, state: state(now: now), now: now)

        XCTAssertEqual(evidence.count, 3, "only the 3 work-context episodes become evidence")
        XCTAssertEqual(ctx.priorCravingsInContext, 3)
        XCTAssertEqual(ctx.recentLapsed, 1)
        XCTAssertEqual(ctx.recentResisted, 2)
        // todayDescriptor = the most recent work episode's descriptor.
        XCTAssertEqual(ctx.todayDescriptor, "mentalExhaustion")
        // Grounding: evidenceIDs are exactly the evidence item ids.
        XCTAssertEqual(Set(ctx.evidenceIDs), Set(evidence.map(\.id)))
        // Outcome mapping passed→resisted, vaped→lapsed.
        XCTAssertEqual(Set(evidence.map(\.outcome)), ["resisted", "lapsed"])
    }

    func testHourBucketAndWeekdayKind() {
        XCTAssertEqual(AgentContextBuilder.hourBucket(17), "lateAfternoon")
        XCTAssertEqual(AgentContextBuilder.hourBucket(20), "evening")
        XCTAssertEqual(AgentContextBuilder.hourBucket(3), "night")
        XCTAssertEqual(AgentContextBuilder.mapOutcome("passed"), "resisted")
        XCTAssertEqual(AgentContextBuilder.mapOutcome("vaped"), "lapsed")
        XCTAssertNil(AgentContextBuilder.mapOutcome("stillCraving"))
    }

    // MARK: - Real descriptor sourcing (CravingTrigger → episode descriptor)

    func testDescriptorSourcedFromRealTrigger() {
        XCTAssertEqual(AgentEpisodeBuilder.descriptor(for: .stress), "stress")
        XCTAssertEqual(AgentEpisodeBuilder.descriptor(for: .social), "social")
        // An uncertain moment must not form a spurious cluster.
        XCTAssertNil(AgentEpisodeBuilder.descriptor(for: .unknown))
        XCTAssertNil(AgentEpisodeBuilder.descriptor(for: nil))
    }

    func testAgentEpisodeCarriesDescriptor() {
        let record = AgentAuditRecord(
            signal: .leftSavedWorkRegion, placeLabel: "work", confidence: .high,
            actionID: .startPreparedPause, reason: "left work",
            citedEvidenceIDs: [], decidedAt: Date(), source: .claude)
        let episode = AgentEpisodeBuilder.episode(
            from: record, cravingOutcome: .gaveIn,
            descriptor: AgentEpisodeBuilder.descriptor(for: .stress))
        XCTAssertEqual(episode.descriptor, "stress")
        XCTAssertEqual(episode.outcome, "vaped")
        // And that descriptor becomes the evidence the agent reasons across.
        var state = PersonalRecoveryState.empty
        state.recentEpisodes = [episode]
        let (_, evidence) = AgentContextBuilder.build(
            signal: .leftSavedWorkRegion, placeLabel: "work", preparation: .prepared,
            preparedMinutes: 5, state: state)
        XCTAssertEqual(evidence.first?.descriptor, "stress")
    }

    // MARK: - Rule vs. Puffley comparison (AI-necessity beat)

    private func ruleEligibleContext() -> RiskContext {
        RiskContext(signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
                    priorCravingsInContext: 5, preparation: .prepared, preparedDelayMinutes: 5,
                    recentResisted: 3, recentLapsed: 2, firedAt: Date(),
                    evidenceIDs: ["a", "b", "c"], todayDescriptor: "stress")
    }

    func testComparisonActedCarriesRuleAndClaude() {
        let ctx = ruleEligibleContext()
        let proposal = AgentProposal(
            contextInterpretation: "Today looks like your harder afternoons.",
            confidence: .medium, supportingEvidenceIDs: ["a", "b"],
            proposedActionID: .startPreparedPause, userFacingReason: "left work",
            alternativeInterpretation: "or an ordinary day", contradictingEvidenceIDs: ["c"])
        let cmp = AgentReasoningComparisonBuilder.make(context: ctx, outcome: .action(proposal))
        XCTAssertTrue(cmp.ruleWouldAct, "prepared + enough prior cravings → the blind rule fires")
        XCTAssertFalse(cmp.ruleLine.isEmpty)
        XCTAssertTrue(cmp.claudeActed)
        XCTAssertEqual(cmp.supportingCount, 2)
        XCTAssertEqual(cmp.contradictingCount, 1)
        XCTAssertEqual(cmp.claudeRead, "Today looks like your harder afternoons.")
    }

    func testComparisonHeldBackShowsRuleWouldFire() {
        let ctx = ruleEligibleContext()   // rule WOULD fire...
        let cmp = AgentReasoningComparisonBuilder.make(
            context: ctx, outcome: .noAction(interpretation: "Today looks like your easy evenings.", alternative: nil))
        XCTAssertTrue(cmp.ruleWouldAct, "the rule would have fired here")
        XCTAssertFalse(cmp.claudeActed, "...but Claude held back — the necessity beat")
    }

    // MARK: - validateOutcome (three-way)

    private let ctx = RiskContext(
        signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
        priorCravingsInContext: 3, preparation: .prepared, preparedDelayMinutes: 5,
        recentResisted: 1, recentLapsed: 2, firedAt: Date(),
        evidenceIDs: ["a", "b", "c"], todayDescriptor: "mentalExhaustion")

    func testOutcomeActionCarriesAlternativeAndContradiction() {
        let wire = AgentProposalWire(
            contextInterpretation: "Today resembles the lapse-prone cluster.",
            confidence: "medium", supportingEvidenceIDs: ["a", "b"],
            proposedActionID: "startPreparedPause",
            userFacingReason: "This window has preceded cravings before.",
            alternativeInterpretation: "It could be an ordinary end of day.",
            contradictingEvidenceIDs: ["c"])
        guard case .success(.action(let p)) = AgentProposalValidator.validateOutcome(wire, context: ctx) else {
            return XCTFail("expected action")
        }
        XCTAssertEqual(p.contradictingEvidenceIDs, ["c"])
        XCTAssertEqual(p.alternativeInterpretation, "It could be an ordinary end of day.")
    }

    func testOutcomeNoActionIsRespectedNotRejected() {
        let wire = AgentProposalWire(
            contextInterpretation: "Today looks like the resisted cluster.",
            confidence: "low", supportingEvidenceIDs: [], proposedActionID: "none",
            userFacingReason: "", contradictingEvidenceIDs: ["a"])
        guard case .success(.noAction(let interp, _)) = AgentProposalValidator.validateOutcome(wire, context: ctx) else {
            return XCTFail("expected no-action")
        }
        XCTAssertFalse(interp.isEmpty)
    }

    func testOutcomeRejectsUngroundedContradiction() {
        let wire = AgentProposalWire(
            contextInterpretation: "x", confidence: "high", supportingEvidenceIDs: ["a"],
            proposedActionID: "startPreparedPause", userFacingReason: "y",
            contradictingEvidenceIDs: ["zzz"])   // not in evidenceIDs
        guard case .failure(.evidenceNotGrounded) = AgentProposalValidator.validateOutcome(wire, context: ctx) else {
            return XCTFail("expected evidenceNotGrounded")
        }
    }

    func testOutcomeRejectsPredictionInAlternative() {
        let wire = AgentProposalWire(
            contextInterpretation: "x", confidence: "high", supportingEvidenceIDs: ["a"],
            proposedActionID: "startPreparedPause", userFacingReason: "y",
            alternativeInterpretation: "you are about to vape")
        guard case .failure(.prohibitedLanguage) = AgentProposalValidator.validateOutcome(wire, context: ctx) else {
            return XCTFail("expected prohibitedLanguage")
        }
    }

    // MARK: - Wire decoding (server JSON shape)

    func testWireDecodesServerJSON() throws {
        let json = """
        {"interpretation":"Today resembles the lapse cluster.",
         "alternativeInterpretation":"Could be routine.",
         "confidence":"medium",
         "supportingEvidenceIDs":["a","b"],
         "contradictingEvidenceIDs":["c"],
         "proposedActionID":"startPreparedPause",
         "userFacingReason":"This has preceded cravings before."}
        """.data(using: .utf8)!
        let wire = try JSONDecoder().decode(AgentProposalWire.self, from: json)
        XCTAssertEqual(wire.contextInterpretation, "Today resembles the lapse cluster.")
        XCTAssertEqual(wire.alternativeInterpretation, "Could be routine.")
        XCTAssertEqual(wire.contradictingEvidenceIDs, ["c"])
        XCTAssertEqual(wire.proposedActionID, "startPreparedPause")
    }

    func testWireDecodesNoActionWithNullAlternative() throws {
        let json = """
        {"interpretation":"Looks ordinary.","alternativeInterpretation":null,
         "confidence":"low","supportingEvidenceIDs":[],"contradictingEvidenceIDs":[],
         "proposedActionID":"none","userFacingReason":""}
        """.data(using: .utf8)!
        let wire = try JSONDecoder().decode(AgentProposalWire.self, from: json)
        XCTAssertNil(wire.alternativeInterpretation)
        XCTAssertEqual(wire.proposedActionID, "none")
    }
}
