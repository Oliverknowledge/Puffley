import XCTest
import SwiftUI
@testable import Puffley

/// The scope statement — what Puffley is, and the three things it is not.
///
/// This exists because the claim is easy to weaken by accident. A later edit that
/// softens "never" into "generally", or drops the emergency line to save space, would
/// change what the app promises without anyone noticing in review.
@MainActor
final class WhatPuffleyIsNotTests: XCTestCase {

    /// The three limits are named concretely — diagnosis, dosage, and replacing a real
    /// professional. A single blanket phrase invites the reading that everything else
    /// in the app *is* clinical instruction.
    func testAllThreeLimitsAreNamed() {
        let all = WhatPuffleyIsNotCard.Copy.limits.joined(separator: " ").lowercased()

        XCTAssertTrue(all.contains("condition"), "the diagnosis limit must be stated")
        XCTAssertTrue(all.contains("take") && all.contains("how much"),
                      "the dosage limit must be stated")
        XCTAssertTrue(all.contains("gp") || all.contains("pharmacist"),
                      "the app must name a real professional it does not replace")
        XCTAssertEqual(WhatPuffleyIsNotCard.Copy.limits.count, 3,
                       "three limits — adding a fourth means re-reading whether it is honest")
    }

    /// The limits are absolute. "Generally", "usually" or "shouldn't" would turn a
    /// guarantee into a preference.
    func testTheLimitsAreNotHedged() {
        for line in WhatPuffleyIsNotCard.Copy.limits {
            let lower = line.lowercased()
            for hedge in ["generally", "usually", "typically", "in most cases", "tries not to"] {
                XCTAssertFalse(lower.contains(hedge),
                               "\"\(line)\" hedges a limit that must be absolute")
            }
            XCTAssertTrue(lower.contains("doesn't") || lower.contains("does not") || lower.contains("never"),
                          "\"\(line)\" must state a limit plainly")
        }
    }

    /// An emergency route is the one thing a health-adjacent app must not omit, and it
    /// must point somewhere real rather than back into the product.
    func testTheEmergencyLineSendsThemElsewhere() {
        let e = WhatPuffleyIsNotCard.Copy.emergency.lowercased()
        XCTAssertTrue(e.contains("emergency"), "the emergency route must be named")
        XCTAssertTrue(e.contains("professional") || e.contains("health"),
                      "it must point at a person, not a screen")
        XCTAssertTrue(e.contains("can't") || e.contains("cannot"),
                      "Puffley must admit it cannot help with that")
    }

    /// The card describes limits, so the prohibited-language rules that police Puffley's
    /// *claims* must not fire on it — and its own copy must not overclaim either.
    func testTheCopyIsCleanUnderTheAppsOwnRules() {
        let strings = [WhatPuffleyIsNotCard.Copy.headline,
                       WhatPuffleyIsNotCard.Copy.emergency] + WhatPuffleyIsNotCard.Copy.limits
        for text in strings {
            XCTAssertFalse(text.contains("!"), "no exclamation in a scope statement")
            XCTAssertFalse(text.lowercased().contains("medical advice"),
                           "naming the concrete limit beats the blanket phrase")
        }
    }

    func testItRenders() {
        XCTAssertNotNil(ImageRenderer(content:
            WhatPuffleyIsNotCard().frame(width: 390)).uiImage)
    }
}
