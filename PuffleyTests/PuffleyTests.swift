import XCTest
@testable import Puffley

/// Phase 1 test target setup check.
///
/// Owned by Agent C. Kept minimal — its only job is to fail to *compile*,
/// not merely fail, if `@testable import Puffley` breaks.
final class PuffleyProjectSetupTests: XCTestCase {

    func testTestTargetIsWiredToAppTarget() {
        XCTAssertNotNil(PuffleyApp.self)
    }
}
