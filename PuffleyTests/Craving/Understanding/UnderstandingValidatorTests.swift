import XCTest
@testable import Puffley

/// The in-app understanding validator (craving-understanding contract §4): a valid
/// observational message passes; causal claims about the craving (U5), clinical
/// diagnosis, predictive/shame language, an out-of-set trigger, over-length, control
/// characters, and a mismatched delay length all FAIL closed.
final class UnderstandingValidatorTests: XCTestCase {

    private func request(move: String = "delay:5") -> UnderstandingRequest {
        UnderstandingRequest(userText: "friends are vaping",
                             context: UnderstandingContext(recommendedMove: move, timeWindowLabel: "4–6 PM",
                                                           typicalCravingSeconds: 180,
                                                           recentPassRate: PassRateFacts(passed: 4, total: 6),
                                                           confidence: .emerging))
    }
    private func response(_ message: String, trigger: CravingTrigger = .social,
                          conf: TriggerConfidence = .high, safety: SafetyFlag = .none) -> UnderstandingResponse {
        UnderstandingResponse(message: message, trigger: trigger, triggerConfidence: conf, safetyFlag: safety)
    }
    private func isFailure(_ r: UnderstandingResponse, _ req: UnderstandingRequest? = nil) -> Bool {
        if case .failure = UnderstandingValidator.validate(r, against: req ?? request()) { return true }
        return false
    }

    func testValidObservationalMessagePasses() {
        let r = response("It sounds like the people around you are part of this moment. Just the next few minutes.")
        if case .failure(let e) = UnderstandingValidator.validate(r, against: request()) {
            XCTFail("valid message rejected: \(e)")
        }
    }

    func testCausalClaimAboutCravingFails() {
        XCTAssertTrue(isFailure(response("This is the situation more than the craving. Just a few minutes.")))
        XCTAssertTrue(isFailure(response("It's really about stress. Just a few minutes.")))
        XCTAssertTrue(isFailure(response("This is stress, not nicotine. Just a few minutes.")))
    }

    func testDiagnosisFails() {
        XCTAssertTrue(isFailure(response("You're depressed — just take a few minutes.")))
        XCTAssertTrue(isFailure(response("You have anxiety. Just a few minutes.")))
    }

    func testPredictiveAndShameFailViaSharedDenylist() {
        XCTAssertTrue(isFailure(response("You'll crave again soon. Just a few minutes.")))
        XCTAssertTrue(isFailure(response("You failed today. Just a few minutes.")))
    }

    func testTriggerNotInAllowedSetFails() {
        // Force an out-of-set trigger by decoding — allowedTriggers is always the full
        // set, so this exercises the guard directly via a hand-built request.
        var req = request()
        req = UnderstandingRequest(userText: "x", context: UnderstandingContext(
            recommendedMove: "delay:5", timeWindowLabel: nil, typicalCravingSeconds: nil,
            recentPassRate: nil, confidence: .defaulting))
        // Rebuild with a restricted allowed list via JSON to simulate a narrowed contract.
        let narrowed = try! JSONDecoder().decode(UnderstandingRequest.self, from:
            Data(#"{"schemaVersion":1,"userText":"x","recommendedMove":"delay:5","allowedTriggers":["stress"],"confidence":"defaulting"}"#.utf8))
        _ = req
        XCTAssertTrue(isFailure(response("ok, a few minutes", trigger: .social), narrowed))
    }

    func testOverLengthFails() {
        XCTAssertTrue(isFailure(response(String(repeating: "a", count: 241))))
    }

    func testControlCharactersFail() {
        XCTAssertTrue(isFailure(response("ok\u{0007} a few minutes")))
    }

    func testMismatchedDelayMinutesFails() {
        XCTAssertTrue(isFailure(response("Just take the next 10 minutes."), request(move: "delay:5")))
    }

    func testMatchingDelayMinutesPasses() {
        if case .failure = UnderstandingValidator.validate(response("Just the next 5 minutes."), against: request(move: "delay:5")) {
            XCTFail("matching minutes should pass")
        }
    }
}
