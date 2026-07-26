import XCTest
@testable import Puffley

/// JSON contract fidelity (claude-planner-api-contract §1, §2). The packet and
/// response must round-trip losslessly, and — the security property — an unknown
/// `EvidenceField` value must FAIL to decode so the client routes to the
/// deterministic fallback (§8) rather than trusting an unrecognised citation key.
final class ClaudeCodableTests: XCTestCase {

    // MARK: - Round trips

    func testPacketRoundTripsWithComparison() throws {
        let packet = CP.packet(comparison: CP.comparisonFacts)
        let data = try JSONEncoder().encode(packet)
        let decoded = try JSONDecoder().decode(PreparationEvidencePacket.self, from: data)
        XCTAssertEqual(decoded, packet)
    }

    func testPacketRoundTripsWithoutComparison() throws {
        let packet = CP.packet(comparison: nil)
        let data = try JSONEncoder().encode(packet)
        let decoded = try JSONDecoder().decode(PreparationEvidencePacket.self, from: data)
        XCTAssertEqual(decoded, packet)
        XCTAssertNil(decoded.preparednessComparison)
    }

    func testResponseRoundTrips() throws {
        let response = CP.response(environmentalID: "move-vape", refs: [
            EvidenceReference(field: .timeWindow, claim: "Your busiest window is 4–6 PM."),
            EvidenceReference(field: .topBucketCount, claim: "24 events fell in that window."),
        ], limitations: ["Describes what you logged, not why.", "A pattern, not the future."])
        let data = try JSONEncoder().encode(response)
        let decoded = try JSONDecoder().decode(ClaudePreparationResponse.self, from: data)
        XCTAssertEqual(decoded, response)
    }

    func testResponseRoundTripsWithNilEnvironmentalAction() throws {
        let response = CP.response(environmentalID: nil)
        let data = try JSONEncoder().encode(response)
        let decoded = try JSONDecoder().decode(ClaudePreparationResponse.self, from: data)
        XCTAssertEqual(decoded, response)
        XCTAssertNil(decoded.environmentalActionID)
    }

    // MARK: - Unknown enum values fail decoding (route to fallback)

    private func decodeResponse(_ json: String) throws -> ClaudePreparationResponse {
        try JSONDecoder().decode(ClaudePreparationResponse.self, from: Data(json.utf8))
    }

    func testUnknownEvidenceFieldFailsToDecode() {
        let json = """
        {
          "schemaVersion": 1,
          "patternSummary": "ok",
          "planSummary": "ok",
          "suggestedPreparationOffsetMinutes": 10,
          "suggestedDelayMinutes": 5,
          "replacementActionID": "cold-drink",
          "environmentalActionID": null,
          "copingStatement": "ok",
          "evidenceReferences": [{ "field": "wormhole", "claim": "unknown key" }],
          "limitations": []
        }
        """
        XCTAssertThrowsError(try decodeResponse(json),
                             "an unknown EvidenceField value must fail decoding, not be silently trusted")
    }

    func testKnownEvidenceFieldDecodesSuccessfully() throws {
        let json = """
        {
          "schemaVersion": 1,
          "patternSummary": "ok",
          "planSummary": "ok",
          "suggestedPreparationOffsetMinutes": 10,
          "suggestedDelayMinutes": 5,
          "replacementActionID": "cold-drink",
          "environmentalActionID": null,
          "copingStatement": "ok",
          "evidenceReferences": [{ "field": "timeWindow", "claim": "known key" }],
          "limitations": []
        }
        """
        let decoded = try decodeResponse(json)
        XCTAssertEqual(decoded.evidenceReferences.first?.field, .timeWindow)
    }

    func testMissingRequiredResponseFieldFailsToDecode() {
        // No suggestedDelayMinutes — a malformed reply must fail closed (§8).
        let json = """
        {
          "schemaVersion": 1,
          "patternSummary": "ok",
          "planSummary": "ok",
          "suggestedPreparationOffsetMinutes": 10,
          "replacementActionID": "cold-drink",
          "environmentalActionID": null,
          "copingStatement": "ok",
          "evidenceReferences": [{ "field": "timeWindow", "claim": "k" }],
          "limitations": []
        }
        """
        XCTAssertThrowsError(try decodeResponse(json))
    }
}
