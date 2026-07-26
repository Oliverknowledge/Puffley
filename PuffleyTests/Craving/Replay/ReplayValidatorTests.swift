import XCTest
@testable import Puffley

/// Fail-closed in-app re-validation of `/v1/replay` (craving-replay contract §6). Every
/// rule that protects P-R2/P-R3/P-R4 is asserted here; mirrors `replayValidate.js`.
final class ReplayValidatorTests: XCTestCase {

    private func request() -> ReplayRequest {
        ReplayRequest(userText: "finished work, walked past the shop, one won't matter",
                      contextLabel: "work", timeLabel: "around 5 PM",
                      interventionLabel: "a 5-minute pause", outcomeLabel: "the craving passed",
                      wasPrepared: false)
    }

    private func event(kind: ReplayEventKind = .context, source: ReplayEventSource = .userReported,
                       text: String = "You said you'd finished work.",
                       confidence: ReplayConfidence = .high,
                       ids: [String] = ["userText"]) -> ReplayResponseEvent {
        ReplayResponseEvent(kind: kind, source: source, text: text, confidence: confidence,
                            supportingInputIDs: ids)
    }

    private func response(_ events: [ReplayResponseEvent],
                          observation: String? = "The craving may have begun building earlier.",
                          earlier: ReplayEarlierPointWire? = ReplayEarlierPointWire(label: "As work ends", reason: "Earliest supported context.")) -> ReplayResponse {
        ReplayResponse(events: events, observation: observation, suggestedEarlierPoint: earlier)
    }

    private func assertRejects(_ r: ReplayResponse, _ message: String) {
        if case .success = ReplayValidator.validate(r, against: request()) { XCTFail("should reject: \(message)") }
    }

    func testValidResponseSucceeds() {
        let r = response([event(), event(kind: .thought, source: .claudeInterpretation,
                                         text: "This may have been a negotiation thought.", confidence: .low)])
        guard case .success(let leadUp) = ReplayValidator.validate(r, against: request()) else {
            return XCTFail("valid response should pass")
        }
        XCTAssertEqual(leadUp.events.count, 2)
        XCTAssertEqual(leadUp.events.map(\.order), [0, 1])
        XCTAssertTrue(leadUp.events.allSatisfy { $0.timestamp == nil })  // no times from Claude
        XCTAssertNotNil(leadUp.observation)
        XCTAssertNotNil(leadUp.earlierPoint)
    }

    func testRejectsSchemaMismatch() {
        assertRejects(ReplayResponse(schemaVersion: 2, events: [event()], observation: nil, suggestedEarlierPoint: nil), "schema")
    }
    func testRejectsTooManyEvents() {
        assertRejects(response(Array(repeating: event(), count: 7)), "too many events")
    }
    func testRejectsEngineOwnedKinds() {
        for k in [ReplayEventKind.craving, .intervention, .outcome] {
            assertRejects(response([event(kind: k)]), "kind \(k)")
        }
    }
    func testRejectsAppRecordedSource() {
        assertRejects(response([event(source: .appRecorded)]), "appRecorded source")
    }
    func testRejectsEmptyProvenance() {
        assertRejects(response([event(ids: [])]), "empty provenance")
    }
    func testRejectsDisallowedProvenance() {
        assertRejects(response([event(ids: ["timestamp"])]), "provenance timestamp")
    }
    func testRejectsEmptyOrOverlongText() {
        assertRejects(response([event(text: "   ")]), "empty text")
        assertRejects(response([event(text: String(repeating: "x", count: 161))]), "text too long")
    }
    func testRejectsBadConfidence() {
        // confidence is an enum; a raw decode of a bad value would fail decoding, which the
        // provider treats as a failure. Here we assert the enum set is closed.
        XCTAssertNil(ReplayConfidence(rawValue: "certain"))
    }
    func testRejectsCausalLanguage() {
        for bad in ["Work caused your craving.", "You craved because of work.",
                    "The craving started when work ended.", "Work made you vape.",
                    "This proves the trigger.", "It led to a craving.", "due to stress"] {
            assertRejects(response([event(text: bad)]), bad)
        }
    }
    func testRejectsCausalObservation() {
        assertRejects(response([event()], observation: "You vaped because you were stressed."), "causal observation")
    }
    func testRejectsDenylistLanguage() {
        assertRejects(response([event(text: "You'll crave again tomorrow.")]), "predictive")
        assertRejects(response([event(text: "This is your addiction talking.")]), "medical")
        assertRejects(response([event(text: "You failed today.")]), "shame")
    }
    func testRejectsOverlongObservationAndEarlierPoint() {
        assertRejects(response([event()], observation: String(repeating: "x", count: 201)), "obs too long")
        assertRejects(response([event()], earlier: ReplayEarlierPointWire(label: String(repeating: "x", count: 61), reason: "ok")), "label too long")
        assertRejects(response([event()], earlier: ReplayEarlierPointWire(label: "ok", reason: "Because work ends.")), "causal reason")
    }
    func testRejectsControlCharacters() {
        assertRejects(response([event(text: "ok\u{07}bell")]), "control char")
    }

    // Positives: thin/absent optionals are fine.
    func testAcceptsEmptyEvents() {
        guard case .success(let l) = ReplayValidator.validate(
            ReplayResponse(events: [], observation: nil, suggestedEarlierPoint: nil), against: request())
        else { return XCTFail("empty events valid") }
        XCTAssertTrue(l.events.isEmpty)
    }

    // The invented-timestamp guard depends on KEY PRESENCE, so decode real JSON.
    func testRejectsInventedTimestampFromJSON() throws {
        let json = """
        {"schemaVersion":1,"events":[{"kind":"context","source":"userReported","text":"You finished work.","confidence":"high","supportingInputIDs":["userText"],"timestamp":"2026-07-23T17:00:00Z"}],"observation":null,"suggestedEarlierPoint":null}
        """
        let decoded = try JSONDecoder().decode(ReplayResponse.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.events[0].timestampWasProvided)
        if case .success = ReplayValidator.validate(decoded, against: request()) {
            XCTFail("a Claude event carrying a timestamp is an invented time and must be rejected")
        }
    }

    func testAcceptsWhenNoTimestampKey() throws {
        let json = """
        {"schemaVersion":1,"events":[{"kind":"context","source":"userReported","text":"You finished work.","confidence":"high","supportingInputIDs":["userText"]}],"observation":null,"suggestedEarlierPoint":null}
        """
        let decoded = try JSONDecoder().decode(ReplayResponse.self, from: Data(json.utf8))
        XCTAssertFalse(decoded.events[0].timestampWasProvided)
        guard case .success = ReplayValidator.validate(decoded, against: request()) else {
            return XCTFail("no timestamp key → valid")
        }
    }
}
