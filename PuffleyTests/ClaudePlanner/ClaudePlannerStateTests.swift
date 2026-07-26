import XCTest
@testable import Puffley

/// Light, deterministic tests of the planner state machine
/// (claude-planner-api-contract §7–§9). They pin the honesty-critical
/// guarantees: consent gates every request, any client failure yields the
/// deterministic fallback (never a fabricated plan), regenerate is single-use,
/// a stale reply can't overwrite the UI, and save round-trips through the cache.
@MainActor
final class ClaudePlannerStateTests: XCTestCase {

    // MARK: Stub clients

    /// Records call count and returns the deterministic fixture response.
    private final class SpyClient: ClaudePlannerClient, @unchecked Sendable {
        private(set) var callCount = 0
        func plan(for packet: PreparationEvidencePacket) async throws -> ClaudePreparationResponse {
            callCount += 1
            return ClaudePreparationFixture.response(for: packet)
        }
    }

    /// Always throws, to exercise the fallback path.
    private struct ThrowingClient: ClaudePlannerClient {
        let error: ClaudePlannerError
        func plan(for packet: PreparationEvidencePacket) async throws -> ClaudePreparationResponse {
            throw error
        }
    }

    /// Suspends inside `plan(...)` until released, so the stale-response race is
    /// exercised deterministically rather than with sleeps.
    private final class GatedClient: ClaudePlannerClient, @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Never>?
        private var released = false

        func plan(for packet: PreparationEvidencePacket) async throws -> ClaudePreparationResponse {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                lock.lock()
                if released { lock.unlock(); c.resume(); return }
                continuation = c
                lock.unlock()
            }
            return ClaudePreparationFixture.response(for: packet)
        }

        func release() {
            lock.lock()
            released = true
            let c = continuation
            continuation = nil
            lock.unlock()
            c?.resume()
        }
    }

    // MARK: Helpers

    private func windowInsight(withComparison: Bool = false) -> RecoveryInsight {
        RecoveryInsight(
            riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
            confidence: .established, loggingConsistency: .stable, dataState: .sufficient,
            comparison: withComparison
                ? PreparednessComparison(preparedResisted: 6, preparedTotal: 8,
                                         unpreparedResisted: 9, unpreparedTotal: 20)
                : nil,
            evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
                                      bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
    }

    private func makeState(insight: RecoveryInsight,
                           client: ClaudePlannerClient,
                           consented: Bool = false,
                           cache: ClaudePlanCache = InMemoryClaudePlanCache(),
                           source: PlanSource = .live) -> ClaudePlannerState {
        ClaudePlannerState(insight: insight,
                           defaultDelay: .five,
                           client: client,
                           preferences: InMemoryClaudePreferences(claudeEnabled: consented),
                           cache: cache,
                           source: source)
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return }
            await Task.yield()
        }
    }

    // MARK: Unavailable

    func testEmptyInsightIsUnavailableAndSendsNothing() {
        let spy = SpyClient()
        let state = makeState(insight: .empty, client: spy, consented: true)
        XCTAssertNil(state.packet)
        XCTAssertEqual(state.phase, .unavailable)
        state.requestPlan()
        XCTAssertEqual(state.phase, .unavailable)
        XCTAssertEqual(spy.callCount, 0)
    }

    // MARK: Consent gate

    func testRequestWithoutConsentDoesNotSend() {
        let spy = SpyClient()
        let state = makeState(insight: windowInsight(), client: spy, consented: false)
        state.requestPlan()
        XCTAssertEqual(state.phase, .needsConsent)
        XCTAssertEqual(spy.callCount, 0)
        XCTAssertNil(state.response)
    }

    func testGrantConsentLoadsThenResult() async {
        let spy = SpyClient()
        let state = makeState(insight: windowInsight(), client: spy, consented: false)

        state.grantConsent()

        await waitUntil { state.phase == .result }
        XCTAssertEqual(state.phase, .result)
        XCTAssertNotNil(state.response)
        XCTAssertEqual(spy.callCount, 1)
    }

    // MARK: Fallback (never a fabricated plan)

    func testClientFailureFallsBackWithoutFabricatingPlan() async {
        let state = makeState(insight: windowInsight(),
                              client: ThrowingClient(error: .network), consented: true)
        state.requestPlan()
        await waitUntil { state.phase == .fallback }
        XCTAssertEqual(state.phase, .fallback)
        XCTAssertNil(state.response)               // no fake plan
        XCTAssertNil(state.currentEditedResponse)
    }

    func testValidationFailureAlsoFallsBack() async {
        let state = makeState(insight: windowInsight(),
                              client: ThrowingClient(error: .validation("bad")), consented: true)
        state.requestPlan()
        await waitUntil { state.phase == .fallback }
        XCTAssertEqual(state.phase, .fallback)
        XCTAssertNil(state.response)
    }

    // MARK: Regenerate once

    func testRegenerateIsSingleUse() async {
        let spy = SpyClient()
        let state = makeState(insight: windowInsight(), client: spy, consented: true)
        state.requestPlan()
        await waitUntil { state.phase == .result }
        XCTAssertEqual(spy.callCount, 1)
        XCTAssertTrue(state.canRegenerate)

        state.regenerate()
        await waitUntil { state.phase == .result && spy.callCount == 2 }
        XCTAssertEqual(spy.callCount, 2)
        XCTAssertFalse(state.canRegenerate)

        state.regenerate()                          // second attempt is a no-op
        XCTAssertEqual(spy.callCount, 2)
    }

    // MARK: Stale suppression

    func testStaleResponseAfterDismissIsIgnored() async {
        let gated = GatedClient()
        let state = makeState(insight: windowInsight(), client: gated, consented: true)
        state.requestPlan()
        await waitUntil { state.phase == .loading }
        XCTAssertEqual(state.phase, .loading)

        state.dismiss()                             // user left mid-request
        gated.release()                             // late reply arrives

        // Give the continuation a chance to resume; it must not apply.
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(state.phase, .loading)
        XCTAssertNil(state.response)
    }

    // MARK: Save

    func testSavePlanWritesEditedResponseToCache() async {
        let cache = InMemoryClaudePlanCache()
        let state = makeState(insight: windowInsight(), client: SpyClient(),
                              consented: true, cache: cache)
        state.requestPlan()
        await waitUntil { state.phase == .result }

        XCTAssertNil(cache.load())
        XCTAssertFalse(state.isSaved)
        state.savePlan()
        XCTAssertTrue(state.isSaved)
        XCTAssertNotNil(cache.load())
        XCTAssertEqual(cache.load()?.copingStatement, state.editedCopingStatement)
    }

    // MARK: Constrained editing

    func testEditingRejectsValuesOutsideThePacket() async {
        let state = makeState(insight: windowInsight(), client: SpyClient(), consented: true)
        state.requestPlan()
        await waitUntil { state.phase == .result }

        let delayBefore = state.editedDelayMinutes
        state.setDelayMinutes(9999)                 // not a packet option
        XCTAssertEqual(state.editedDelayMinutes, delayBefore)

        let replacementBefore = state.editedReplacementActionID
        state.setReplacementActionID("not-a-real-id")
        XCTAssertEqual(state.editedReplacementActionID, replacementBefore)

        // A valid catalog id is accepted.
        if let valid = state.replacementOptions.last?.id {
            state.setReplacementActionID(valid)
            XCTAssertEqual(state.editedReplacementActionID, valid)
        }

        let environmentalBefore = state.editedEnvironmentalActionID
        state.setEnvironmentalActionID("nope")      // invalid id ignored
        XCTAssertEqual(state.editedEnvironmentalActionID, environmentalBefore)
        XCTAssertNotEqual(state.editedEnvironmentalActionID, "nope")

        state.setEnvironmentalActionID(nil)         // clearing is always allowed
        XCTAssertNil(state.editedEnvironmentalActionID)
    }

    // MARK: Comparison plumbing

    func testComparisonPacketExposesFacts() {
        let state = makeState(insight: windowInsight(withComparison: true),
                              client: SpyClient(), consented: true)
        XCTAssertNotNil(state.preparednessComparison)
        XCTAssertEqual(state.preparednessComparison?.preparedTotal, 8)
    }
}
