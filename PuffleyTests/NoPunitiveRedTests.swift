import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// "No punitive red" — `docs/ui-spec.md` §1: "`#FF3B30`-family red is
/// banned outside `destructive`." `outcomeGood` and `outcomeOver` are the
/// two outcome tokens most at risk of drifting toward a red/alarm colour;
/// this compares their RGB components against iOS's system red
/// (`UIColor.systemRed` ≈ `(1.0, 0.23, 0.19)`) and fails if either token
/// has drifted close to it.
final class NoPunitiveRedTests: XCTestCase {

    /// iOS system red, light-appearance RGB (0–1 scale).
    private let systemRed: (r: CGFloat, g: CGFloat, b: CGFloat) = (1.0, 0.23, 0.19)

    /// Manhattan distance below which a colour is considered "in the
    /// system-red family" for this test's purposes.
    private let redFamilyThreshold: CGFloat = 0.3

    private func rgb(_ color: Color) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let uiColor = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    private func distanceFromSystemRed(_ color: Color) -> CGFloat {
        let c = rgb(color)
        return abs(c.r - systemRed.r) + abs(c.g - systemRed.g) + abs(c.b - systemRed.b)
    }

    func testOutcomeGoodIsNotInSystemRedFamily() {
        XCTAssertGreaterThan(
            distanceFromSystemRed(Palette.outcomeGood),
            redFamilyThreshold,
            "outcomeGood must not resemble iOS system red — success is quiet, never a loud colour (ui-spec §1)"
        )
    }

    func testOutcomeOverIsNotInSystemRedFamily() {
        XCTAssertGreaterThan(
            distanceFromSystemRed(Palette.outcomeOver),
            redFamilyThreshold,
            "outcomeOver must read as 'noted', not 'warning' — unmistakably not alarm (ui-spec §1, §9.3)"
        )
    }
}
