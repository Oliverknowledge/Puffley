import XCTest
import Speech
@testable import Puffley

/// The speech-availability decision logic (craving-understanding contract §8, U2):
/// dictation requires support + authorization, and "on your device" is claimed
/// ONLY on the verified on-device path.
final class SpeechCapabilityTests: XCTestCase {

    private func avail(_ supported: Bool, _ onDevice: Bool, _ auth: SpeechAuthorization) -> SpeechAvailability {
        SpeechAvailability(isSupported: supported, isOnDevice: onDevice, authorization: auth)
    }

    func testCanDictateRequiresSupportAndAuthorization() {
        XCTAssertFalse(avail(false, true, .authorized).canDictate, "no recognizer → can't dictate")
        XCTAssertFalse(avail(true, true, .notDetermined).canDictate, "not authorized yet")
        XCTAssertFalse(avail(true, true, .denied).canDictate)
        XCTAssertTrue(avail(true, false, .authorized).canDictate, "supported + authorized, even off-device")
    }

    func testPrivateOnDeviceOnlyOnVerifiedOnDevicePath() {
        XCTAssertTrue(avail(true, true, .authorized).isPrivateOnDevice)
        XCTAssertFalse(avail(true, false, .authorized).isPrivateOnDevice, "must NOT claim on-device when not verified")
        XCTAssertFalse(avail(true, true, .denied).isPrivateOnDevice, "not while unauthorized")
    }

    func testCanOfferHidesWhenDeniedOrRestrictedOrUnsupported() {
        XCTAssertFalse(avail(true, true, .denied).canOfferDictation)
        XCTAssertFalse(avail(true, true, .restricted).canOfferDictation)
        XCTAssertFalse(SpeechAvailability.unavailable.canOfferDictation)
        XCTAssertTrue(avail(true, false, .notDetermined).canOfferDictation, "offer, then request on first tap")
    }

    func testNormalizeMapsAuthorizationStatuses() {
        XCTAssertEqual(SpeechCapability.normalize(.authorized), .authorized)
        XCTAssertEqual(SpeechCapability.normalize(.denied), .denied)
        XCTAssertEqual(SpeechCapability.normalize(.restricted), .restricted)
        XCTAssertEqual(SpeechCapability.normalize(.notDetermined), .notDetermined)
    }
}
