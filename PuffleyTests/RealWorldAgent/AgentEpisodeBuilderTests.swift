import XCTest
@testable import Puffley

/// The bridge from a finished agent pause to a closed-loop episode — the seam the
/// router uses on pause finish. Proves outcome mapping and that the episode
/// carries the agent's real context (signal, place, acceptance).
final class AgentEpisodeBuilderTests: XCTestCase {

    private let record = AgentAuditRecord(
        signal: .leftSavedWorkRegion, placeLabel: "work", confidence: .high,
        actionID: .startPreparedPause, reason: "You've just left work…",
        citedEvidenceIDs: ["leftWork"], decidedAt: Date(), source: .claude)

    func testOutcomeMapping() {
        XCTAssertEqual(AgentEpisodeBuilder.outcomeString(.resisted), "passed")
        XCTAssertEqual(AgentEpisodeBuilder.outcomeString(.gaveIn), "vaped")
        XCTAssertNil(AgentEpisodeBuilder.outcomeString(nil))
    }

    func testEpisodeCarriesAgentContext() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let at = Date(timeIntervalSince1970: 1_700_000_000) // 17:00 UTC-ish fixed instant
        let episode = AgentEpisodeBuilder.episode(from: record, cravingOutcome: .resisted, now: at, calendar: cal)

        XCTAssertEqual(episode.sensedSignal, "leftSavedWorkRegion")
        XCTAssertEqual(episode.placeLabel, "work")
        XCTAssertEqual(episode.proposedActionID, "startPreparedPause")
        XCTAssertEqual(episode.accepted, true)
        XCTAssertEqual(episode.outcome, "passed")
        XCTAssertEqual(episode.source, "claude")
        XCTAssertEqual(episode.interpretation, "You've just left work…")
    }

    /// End-to-end through the loop: a resisted agent pause, with one prior episode
    /// on file, updates the shared model and the plan.
    @MainActor
    func testFinishedAgentPauseClosesTheLoop() {
        var seed = PersonalRecoveryState.empty
        seed.recentEpisodes.append(AgentEpisodeBuilder.episode(from: record, cravingOutcome: .resisted))
        let loop = RecoveryLoopState(store: InMemoryRecoveryStateStore(seed: seed))

        let episode = AgentEpisodeBuilder.episode(from: record, cravingOutcome: .resisted)
        let outcome = loop.recordEpisode(episode)

        XCTAssertTrue(outcome.changed)
        XCTAssertTrue(outcome.whatChangesNext.contains("pre-arm"))
        XCTAssertTrue(loop.currentState.highRiskContexts.contains { $0.placeLabel == "work" })
    }
}
