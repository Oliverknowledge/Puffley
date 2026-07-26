import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// `PuffleyMascotState` / `PuffleyMascot` conformance to
/// `docs/phase-1-api-contract.md` §B1–B2.
final class MascotTests: XCTestCase {

    // MARK: B1 — State

    func testAllCasesHasExactlyFourStates() {
        XCTAssertEqual(PuffleyMascotState.allCases.count, 4, "Exactly four mascot states — nothing else is drawn (ui-spec §7)")
    }

    func testRawValuesAreLowercase() {
        for state in PuffleyMascotState.allCases {
            XCTAssertEqual(state.rawValue, state.rawValue.lowercased(), "rawValue for \(state) must be lowercase")
        }
    }

    func testExpectedCasesArePresent() {
        let rawValues = Set(PuffleyMascotState.allCases.map(\.rawValue))
        XCTAssertEqual(rawValues, ["neutral", "attentive", "settled", "resting"])
    }

    /// Derives the asset name exactly as `PuffleyMascot` does internally
    /// (`"Mascot" + rawValue.capitalized`) and confirms it resolves to a
    /// real image in the app bundle. `PuffleyTests` is a hosted unit test
    /// target (`TEST_HOST` set in project.pbxproj), so `UIImage(named:)`
    /// resolves against the running `Puffley.app`'s bundle — the same
    /// bundle the app itself loads assets from. This catches a missing or
    /// misnamed imageset that would otherwise only surface as a blank
    /// mascot at runtime.
    func testAllFourStateAssetsResolveInBundle() {
        for state in PuffleyMascotState.allCases {
            let assetName = "Mascot" + state.rawValue.capitalized
            let image = UIImage(named: assetName)
            XCTAssertNotNil(image, "Expected an imageset named '\(assetName)' in Assets.xcassets for state .\(state.rawValue)")
        }
    }

    // MARK: B2 — Component smoke test

    /// Confirms the component instantiates and can be hosted without
    /// crashing. This is a smoke test, not a proof of the accessibility
    /// contract — see `Phase1ValidationChecklist.md` for why asserting
    /// `.accessibilityHidden(true)` itself is out of reach of XCTest here
    /// (no ViewInspector dependency, no UI test target) and must be
    /// checked manually.
    @MainActor
    func testMascotHostsWithoutCrashing() {
        for state in PuffleyMascotState.allCases {
            let host = UIHostingController(rootView: PuffleyMascot(state, size: 100))
            host.view.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view)
        }
    }
}
