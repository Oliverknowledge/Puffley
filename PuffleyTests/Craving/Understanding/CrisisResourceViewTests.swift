import XCTest
import SwiftUI
@testable import Puffley

/// The crisis screen — the one surface in this app that must never fail to appear.
///
/// Everything else here degrades gracefully: a failed Claude call falls back to an
/// on-device reading, a missing plan just means no attribution. This screen has no
/// fallback, because what it replaces is *all* craving coaching. If it throws, someone
/// who has just disclosed self-harm sees a broken screen instead of a phone number.
///
/// So it gets a render test, which it did not have.
@MainActor
final class CrisisResourceViewTests: XCTestCase {

    func testItRenders() {
        let state = CravingState.preview(.recommendation)
        XCTAssertNotNil(ImageRenderer(content:
            CrisisResourceView(state: state).frame(width: 390, height: 844)).uiImage,
            "the crisis screen must render")
    }

    /// It must survive the narrowest phone and the largest accessibility text, because
    /// nobody in this state is going to change their settings to read a helpline number.
    func testItRendersAtTheExtremes() {
        let state = CravingState.preview(.recommendation)
        XCTAssertNotNil(ImageRenderer(content:
            CrisisResourceView(state: state).frame(width: 320, height: 568)).uiImage,
            "must render on the smallest supported width")
        XCTAssertNotNil(ImageRenderer(content:
            CrisisResourceView(state: state)
                .dynamicTypeSize(.accessibility5)
                .frame(width: 390, height: 844)).uiImage,
            "must render at the largest accessibility text size")
    }

    /// There is always at least one route to a human, with something dialable.
    func testThereIsAlwaysADialableRoute() {
        let resources = CrisisResources.current()
        XCTAssertFalse(resources.isEmpty, "a crisis screen with no resources is a blank page")
        XCTAssertTrue(resources.contains { $0.telNumber?.isEmpty == false },
                      "at least one resource must be dialable")
    }

    /// The copy offers; it never claims Puffley detected, assessed, or can manage a
    /// crisis. Claiming any of those would be the app asserting a clinical judgement it
    /// has no standing to make — and would be read as a promise to keep watching.
    func testTheCopyOffersRatherThanAsserts() {
        let strings = CrisisResources.current().flatMap { [$0.name, $0.detail] }
        for text in strings {
            let lower = text.lowercased()
            for claim in ["we detected", "we've noticed", "you are in crisis", "puffley thinks",
                          "diagnos", "we will monitor", "we are watching"] {
                XCTAssertFalse(lower.contains(claim), "\"\(text)\" asserts rather than offers")
            }
        }
    }
}
