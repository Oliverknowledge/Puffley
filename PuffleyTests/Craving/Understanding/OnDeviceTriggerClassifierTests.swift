import XCTest
@testable import Puffley

/// The deterministic on-device fallback classifier (craving-understanding §10):
/// maps words → trigger for storage + generic reflection when Claude is
/// unavailable. Confidence is capped at `.medium` so it can never refine the move.
final class OnDeviceTriggerClassifierTests: XCTestCase {

    private func t(_ s: String) -> CravingTrigger { OnDeviceTriggerClassifier.classify(s).trigger }

    func testMapsTheBriefsExamples() {
        XCTAssertEqual(t("My friends are vaping"), .social)
        XCTAssertEqual(t("I've had the worst day"), .emotional)
        XCTAssertEqual(t("I'm stressed"), .stress)
        XCTAssertEqual(t("I'm drinking"), .alcohol)
        XCTAssertEqual(t("I'm bored"), .boredom)
        XCTAssertEqual(t("I already failed"), .emotional)
        XCTAssertEqual(t("I don't care anymore"), .emotional)
        XCTAssertEqual(t("I'm anxious"), .emotional)
        XCTAssertEqual(t("my girlfriend broke up with me"), .emotional)
    }

    func testConfidenceIsCappedAtMediumOnMatchAndLowOnMiss() {
        XCTAssertEqual(OnDeviceTriggerClassifier.classify("I'm drinking").confidence, .medium)
        let miss = OnDeviceTriggerClassifier.classify("zxcv qwerty")
        XCTAssertEqual(miss.trigger, .unknown)
        XCTAssertEqual(miss.confidence, .low)
    }

    func testNeverReturnsHighSoItCannotRefineTheMove() {
        for s in ["drinking with friends", "worst day, so stressed", "bored at work", "just a habit"] {
            XCTAssertNotEqual(OnDeviceTriggerClassifier.classify(s).confidence, .high)
        }
    }

    func testEmptyIsUnknownLow() {
        let r = OnDeviceTriggerClassifier.classify("   ")
        XCTAssertEqual(r.trigger, .unknown)
        XCTAssertEqual(r.confidence, .low)
    }

    func testDeterministic() {
        XCTAssertEqual(OnDeviceTriggerClassifier.classify("I'm at a party drinking").trigger,
                       OnDeviceTriggerClassifier.classify("I'm at a party drinking").trigger)
    }
}
