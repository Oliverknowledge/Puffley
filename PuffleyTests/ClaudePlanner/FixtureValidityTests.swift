import XCTest
@testable import Puffley

/// The deterministic offline fixture (`ClaudePreparationFixture` /
/// `FixtureClaudePlannerClient`) must ALWAYS produce a contract-valid response
/// for any packet the builder can produce (claude-planner-api-contract §0, §8).
/// It is the guaranteed fallback content, so if it ever failed its own validator
/// the demo/offline path would break. Tests sweep a packet matrix.
final class FixtureValidityTests: XCTestCase {

    /// established/tentative × with/without env actions × with/without comparison
    /// × stable/unknown logging. selectedDefault stays inside the options so the
    /// fixture's delay choice is always allowable.
    private func matrix() -> [PreparationEvidencePacket] {
        var packets: [PreparationEvidencePacket] = []
        for confidence in [EvidenceConfidence.established, .tentative] {
            for env in [ClaudeActionCatalog.environmental, []] {
                for comparison in [CP.comparisonFacts, nil] {
                    for logging in [LoggingConsistencyLabel.stable, .unknown] {
                        packets.append(CP.packet(environmental: env, comparison: comparison,
                                                 confidence: confidence, logging: logging))
                    }
                }
            }
        }
        return packets
    }

    func testFixtureResponseAlwaysPassesValidation() {
        for packet in matrix() {
            CP.assertAccepted(ClaudePreparationFixture.response(for: packet), packet,
                              "confidence=\(packet.confidence) env=\(packet.allowedEnvironmentalActions.count) " +
                              "comparison=\(packet.preparednessComparison != nil) logging=\(packet.loggingConsistency)")
        }
    }

    func testFixtureIsDeterministic() {
        for packet in matrix() {
            let a = ClaudePreparationFixture.response(for: packet)
            let b = ClaudePreparationFixture.response(for: packet)
            XCTAssertEqual(a, b, "same packet must yield an identical response")
        }
    }

    func testFixtureNeverCitesAComparisonAbsentFromPacket() {
        for packet in matrix() where packet.preparednessComparison == nil {
            let response = ClaudePreparationFixture.response(for: packet)
            XCTAssertFalse(response.evidenceReferences.contains { $0.field == .preparednessComparison },
                           "fixture must not cite a comparison the packet did not supply")
        }
    }

    func testFixtureOnlyUsesActionIDsFromPacket() {
        for packet in matrix() {
            let response = ClaudePreparationFixture.response(for: packet)
            let replIDs = Set(packet.allowedReplacementActions.map(\.id))
            XCTAssertTrue(replIDs.contains(response.replacementActionID),
                          "replacement id must come from the packet allowlist")
            if let env = response.environmentalActionID {
                let envIDs = Set(packet.allowedEnvironmentalActions.map(\.id))
                XCTAssertTrue(envIDs.contains(env), "environmental id must come from the packet allowlist")
            }
        }
    }

    func testFixtureOmitsEnvironmentalActionWhenPacketHasNone() {
        let packet = CP.packet(environmental: [])
        let response = ClaudePreparationFixture.response(for: packet)
        XCTAssertNil(response.environmentalActionID,
                     "no environmental actions offered => none selected")
    }

    func testFixtureDelayIsTheSelectedDefault() {
        let packet = CP.packet(defaultDelay: 10)
        let response = ClaudePreparationFixture.response(for: packet)
        XCTAssertEqual(response.suggestedDelayMinutes, 10)
        XCTAssertTrue(packet.currentDelayOptionsMinutes.contains(response.suggestedDelayMinutes))
    }

    func testFixtureAddsConfidenceReferenceOnlyWhenEstablished() {
        let established = ClaudePreparationFixture.response(for: CP.packet(confidence: .established))
        XCTAssertTrue(established.evidenceReferences.contains { $0.field == .confidence })

        let tentative = ClaudePreparationFixture.response(for: CP.packet(confidence: .tentative))
        XCTAssertFalse(tentative.evidenceReferences.contains { $0.field == .confidence })
    }

    // MARK: - The client wraps the fixture

    func testFixtureClientReturnsTheFixtureResponse() async throws {
        for packet in matrix() {
            let planned = try await FixtureClaudePlannerClient().plan(for: packet)
            XCTAssertEqual(planned, ClaudePreparationFixture.response(for: packet),
                           "FixtureClaudePlannerClient must return the deterministic fixture response")
        }
    }

    // MARK: - End-to-end: builder -> fixture -> validator

    func testBuiltPacketFeedsAValidFixtureResponse() throws {
        let insight = CP.insight(logging: .stable, comparison: CP.defaultComparison)
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five))
        CP.assertAccepted(ClaudePreparationFixture.response(for: packet), packet)
    }
}
