import XCTest
import SwiftUI
@testable import Puffley

/// Compile-time conformance to `docs/phase-1-api-contract.md`.
///
/// These tests do not assert much at runtime — their real job is to fail
/// to *compile* the moment a component's initializer drifts from the frozen
/// contract (renamed parameter, changed default, removed overload, etc).
/// Every documented initializer form is exercised, including the
/// default-argument shorthand callers rely on (e.g. `PrimaryButton("x") {}`
/// relying on `isEnabled` defaulting to `true`).
@MainActor
final class APIContractConformanceTests: XCTestCase {

    // MARK: A4 — Buttons

    func testPrimaryButtonSignature() {
        _ = PrimaryButton("Continue") {}
        _ = PrimaryButton("Continue", isEnabled: false) {}
        _ = PrimaryButton("Continue", isEnabled: true, action: {})
    }

    func testSecondaryButtonSignature() {
        _ = SecondaryButton("I'll set this later") {}
        _ = SecondaryButton("I'll set this later", isEnabled: false) {}
    }

    func testTertiaryButtonSignature() {
        _ = TertiaryButton("How this works") {}
        _ = TertiaryButton("How this works", isEnabled: false) {}
    }

    func testLogButtonSignature() {
        _ = LogButton(kind: .increment, title: "+1") {}
        _ = LogButton(kind: .batch, title: "+5") {}
    }

    func testLogButtonKindHasBothCases() {
        let kinds: [LogButtonKind] = [.increment, .batch]
        XCTAssertEqual(kinds.count, 2)
    }

    func testCravingButtonSignature() {
        _ = CravingButton("I'm having a craving") {}
    }

    func testDestructiveButtonSignature() {
        _ = DestructiveButton("Delete all data") {}
    }

    // MARK: A5 — Cards

    func testBaseCardSignature() {
        _ = BaseCard { Text("Card content") }
    }

    func testStatTileSignature() {
        _ = StatTile(label: "Today", value: "12")
        _ = StatTile(label: "Today", value: "12", context: "of 15 target")
        _ = StatTile(label: "Today", value: "12", delta: "-18%")
        _ = StatTile(label: "Today", value: "12", context: "of 15 target", delta: "-18%")
    }

    func testOptionRowSignature() {
        _ = OptionRow(title: "Gentle", isSelected: false) {}
        _ = OptionRow(title: "Gentle", subtitle: "A slow, comfortable taper.", isSelected: true) {}
    }

    func testSpeechBubbleSignature() {
        _ = SpeechBubble("How did today go?")
    }

    // MARK: A6 — Badge & progress

    func testEstimateBadgeSignature() {
        _ = EstimateBadge(isEstimate: true)
        _ = EstimateBadge(isEstimate: false)
    }

    func testOnboardingProgressBarSignature() {
        _ = OnboardingProgressBar(step: 1, of: 3)
        _ = OnboardingProgressBar(step: 2, of: 3)
        _ = OnboardingProgressBar(step: 3, of: 3)
    }

    // MARK: B2 — Mascot

    func testPuffleyMascotSignature() {
        _ = PuffleyMascot(.neutral)
        _ = PuffleyMascot(.attentive, size: 72)
    }

    // MARK: C1 — Gallery

    func testComponentGallerySignature() {
        _ = ComponentGallery()
    }
}
