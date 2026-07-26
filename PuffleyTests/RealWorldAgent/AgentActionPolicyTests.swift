import XCTest
@testable import Puffley

/// Real-World Recovery Agent — the deterministic policy is the safety boundary,
/// so every gate and every error path the contract lists is pinned here. Claude
/// proposes; these tests prove the engine only ever *surfaces* when it is safe to.
final class AgentActionPolicyTests: XCTestCase {

    // MARK: Fixtures

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    /// A context that, with a good proposal and full permissions, WILL surface.
    private func healthyContext(firedAt: Date? = nil) -> RiskContext {
        RiskContext(signal: .leftSavedWorkRegion, placeLabel: "work",
                    localHour: 17, weekday: 4, priorCravingsInContext: 6,
                    preparation: .prepared, preparedDelayMinutes: 5,
                    recentResisted: 4, recentLapsed: 1,
                    firedAt: firedAt ?? t0,
                    evidenceIDs: ["leftWork", "usualWindow", "priorCravings"])
    }

    private func proposal(confidence: AgentConfidence = .high,
                          action: AgentActionID = .startPreparedPause,
                          evidence: [String] = ["leftWork", "usualWindow"]) -> AgentProposal {
        AgentProposal(contextInterpretation: "Leaving work has often preceded a craving.",
                      confidence: confidence, supportingEvidenceIDs: evidence,
                      proposedActionID: action,
                      userFacingReason: "You've just left work, and this has been a difficult window before.")
    }

    private let fullPermissions = AgentPermissions(locationAuthorized: true, agentOptedIn: true, crisisActive: false)

    private func decide(_ p: AgentProposal, _ ctx: RiskContext, _ perms: AgentPermissions,
                        config: AgentPolicyConfig = .default, lastFiredAt: Date? = nil,
                        now: Date? = nil) -> PolicyDecision {
        AgentActionPolicy.decide(proposal: p, context: ctx, permissions: perms, config: config,
                                 source: .claude, lastFiredAt: lastFiredAt, now: now ?? t0)
    }

    // MARK: Happy path

    func testSurfacesWhenEveryGatePasses() {
        let decision = decide(proposal(), healthyContext(), fullPermissions)
        guard case .surface(let action, let reason, let provenance) = decision else {
            return XCTFail("expected surface, got \(decision)")
        }
        XCTAssertEqual(action, .startPreparedPause)
        XCTAssertFalse(reason.isEmpty)
        XCTAssertEqual(provenance.source, .claude)
        XCTAssertEqual(provenance.signal, .leftSavedWorkRegion)
        XCTAssertEqual(provenance.placeLabel, "work")
        XCTAssertEqual(provenance.citedEvidenceIDs, ["leftWork", "usualWindow"])
        XCTAssertEqual(provenance.decidedAt, t0)
    }

    // MARK: Protective gates (order matters — most protective first)

    func testCrisisActiveSuppressesEvenWithEverythingElseValid() {
        let perms = AgentPermissions(locationAuthorized: true, agentOptedIn: true, crisisActive: true)
        XCTAssertEqual(decide(proposal(), healthyContext(), perms), .suppress(.crisisActive))
    }

    func testNotOptedInSuppresses() {
        let perms = AgentPermissions(locationAuthorized: true, agentOptedIn: false, crisisActive: false)
        XCTAssertEqual(decide(proposal(), healthyContext(), perms), .suppress(.notOptedIn))
    }

    func testLocationPermissionDeniedSuppressesForLocationSignal() {
        let perms = AgentPermissions(locationAuthorized: false, agentOptedIn: true, crisisActive: false)
        XCTAssertEqual(decide(proposal(), healthyContext(), perms), .suppress(.permissionDenied))
    }

    func testNonLocationSignalDoesNotNeedLocationPermission() {
        // A commute (motion/time) signal must not be blocked by location denial.
        let ctx = RiskContext(signal: .commuteStarted, placeLabel: "commute", localHour: 18, weekday: 3,
                              priorCravingsInContext: 4, preparation: .prepared, preparedDelayMinutes: 5,
                              recentResisted: 2, recentLapsed: 1, firedAt: t0, evidenceIDs: ["commute"])
        let perms = AgentPermissions(locationAuthorized: false, agentOptedIn: true, crisisActive: false)
        let p = proposal(evidence: ["commute"])
        if case .suppress(.permissionDenied) = decide(p, ctx, perms) {
            XCTFail("commute signal should not require location permission")
        }
    }

    // MARK: Quality gates

    func testBelowConfidenceSuppresses() {
        XCTAssertEqual(decide(proposal(confidence: .low), healthyContext(), fullPermissions),
                       .suppress(.belowConfidence))
    }

    func testConfigurableConfidenceThreshold() {
        // Raise the bar to .high — a medium proposal is now suppressed.
        let strict = AgentPolicyConfig(minimumConfidence: .high)
        XCTAssertEqual(decide(proposal(confidence: .medium), healthyContext(), fullPermissions, config: strict),
                       .suppress(.belowConfidence))
        // …and a high proposal still surfaces.
        if case .suppress = decide(proposal(confidence: .high), healthyContext(), fullPermissions, config: strict) {
            XCTFail("high confidence should pass a .high threshold")
        }
    }

    func testStaleContextSuppresses() {
        let ctx = healthyContext(firedAt: t0)
        let now = t0.addingTimeInterval(301) // just past the 300s freshness window
        XCTAssertEqual(decide(proposal(), ctx, fullPermissions, now: now), .suppress(.staleContext))
    }

    func testFreshContextInsideWindowSurfaces() {
        let ctx = healthyContext(firedAt: t0)
        let now = t0.addingTimeInterval(120)
        if case .suppress = decide(proposal(), ctx, fullPermissions, now: now) {
            XCTFail("a 2-minute-old signal is still fresh")
        }
    }

    func testInsufficientHistorySuppresses() {
        let ctx = RiskContext(signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
                              priorCravingsInContext: 0, preparation: .prepared, preparedDelayMinutes: 5,
                              recentResisted: 0, recentLapsed: 0, firedAt: t0, evidenceIDs: ["leftWork"])
        XCTAssertEqual(decide(proposal(evidence: ["leftWork"]), ctx, fullPermissions),
                       .suppress(.insufficientHistory))
    }

    func testUnpreparedSuppressesStartPreparedPause() {
        let ctx = RiskContext(signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
                              priorCravingsInContext: 6, preparation: .unprepared, preparedDelayMinutes: nil,
                              recentResisted: 2, recentLapsed: 1, firedAt: t0, evidenceIDs: ["leftWork"])
        XCTAssertEqual(decide(proposal(evidence: ["leftWork"]), ctx, fullPermissions),
                       .suppress(.unprepared))
    }

    // MARK: Cooldown / flapping

    func testOnCooldownSuppresses() {
        let recent = t0.addingTimeInterval(-3600) // 1h ago, inside the default 3h cooldown
        XCTAssertEqual(decide(proposal(), healthyContext(), fullPermissions, lastFiredAt: recent),
                       .suppress(.onCooldown))
    }

    func testPastCooldownSurfaces() {
        let old = t0.addingTimeInterval(-4 * 3600) // 4h ago, past the 3h cooldown
        if case .suppress = decide(proposal(), healthyContext(), fullPermissions, lastFiredAt: old) {
            XCTFail("a 4-hour-old last-fire is past the cooldown")
        }
    }

    func testRepeatedTransitionsAreCollapsedByCooldown() {
        // First transition surfaces and stamps the cooldown.
        guard case .surface(_, _, let record) = decide(proposal(), healthyContext(), fullPermissions) else {
            return XCTFail("first transition should surface")
        }
        // A second identical transition 5 min later is suppressed by that stamp.
        let soon = t0.addingTimeInterval(300)
        let second = decide(proposal(), healthyContext(firedAt: soon), fullPermissions,
                            lastFiredAt: record.decidedAt, now: soon)
        XCTAssertEqual(second, .suppress(.onCooldown))
    }
}
