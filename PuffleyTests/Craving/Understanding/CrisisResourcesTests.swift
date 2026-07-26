import XCTest
@testable import Puffley

/// Locale-aware crisis resources (craving-understanding contract §6, U4): UK users
/// get UK resources, US users get 988, and unmapped regions get a neutral entry
/// that never invents a locale-specific number.
final class CrisisResourcesTests: XCTestCase {

    func testUKResources() {
        let r = CrisisResources.current(region: "GB")
        XCTAssertTrue(r.contains { $0.telNumber == "116123" }, "Samaritans")
        XCTAssertTrue(r.contains { $0.smsNumber == "85258" }, "Shout text line")
        XCTAssertTrue(r.contains { $0.telNumber == "999" }, "UK emergency")
        XCTAssertFalse(r.contains { $0.telNumber == "988" }, "no US 988 for UK users")
    }

    func testUSResources() {
        let r = CrisisResources.current(region: "US")
        XCTAssertTrue(r.contains { $0.telNumber == "988" })
        XCTAssertTrue(r.contains { $0.telNumber == "911" })
        XCTAssertFalse(r.contains { $0.telNumber == "116123" })
    }

    func testUnmappedRegionIsNeutralAndInventsNoNumber() {
        let r = CrisisResources.current(region: "FR")
        XCTAssertFalse(r.isEmpty)
        XCTAssertTrue(r.allSatisfy { $0.telNumber == nil && $0.smsNumber == nil },
                      "no locale-specific number invented for an unmapped region")
    }

    func testNilRegionFallsBackToNeutral() {
        XCTAssertFalse(CrisisResources.current(region: nil).isEmpty)
    }
}
