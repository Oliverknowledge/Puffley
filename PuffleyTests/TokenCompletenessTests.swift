import XCTest
import SwiftUI
@testable import Puffley

/// Token completeness for Agent A's design system, per
/// `docs/phase-1-api-contract.md` §A1–A3 and the values in
/// `docs/ui-spec.md` §3–4.
final class TokenCompletenessTests: XCTestCase {

    // MARK: A1 — Palette (21 tokens: 19 v1 + v2 scrim, selectedBorder)

    func testPaletteHas21Tokens() {
        let tokens: [Color] = [
            Palette.canvas,
            Palette.surface,
            Palette.surfaceSunken,
            Palette.hairline,
            Palette.inkPrimary,
            Palette.inkSecondary,
            Palette.inkTertiary,
            Palette.inkOnColor,
            Palette.primary,
            Palette.primaryBright,
            Palette.primaryTint,
            Palette.primaryPressed,
            Palette.accent,
            Palette.accentTint,
            Palette.accentInk,
            Palette.outcomeGood,
            Palette.outcomeOver,
            Palette.outcomeNeutral,
            Palette.destructive,
            // v2 redesign additions (redesign-api-contract §2).
            Palette.scrim,
            Palette.selectedBorder,
        ]
        XCTAssertEqual(tokens.count, 21, "Palette must expose the 19 v1 tokens plus the two v2 additions (scrim, selectedBorder)")
    }

    // MARK: A2 — Typo (13 roles: 12 scaling Font styles + the hero numeral)

    func testTypoHas12ScalingFontStyles() {
        // The hero numeral is not a `Font` — it's the `heroNumeralFont()`
        // modifier (a `@ScaledMetric` treatment, since no text style is 64pt).
        // The 12 text-style-anchored `Font` styles include the v2 additions
        // `displayXL` and `bodyEmphasis` (redesign-api-contract §2).
        let styles: [Font] = [
            Typo.displayXL,
            Typo.display,
            Typo.title1,
            Typo.title2,
            Typo.headline,
            Typo.body,
            Typo.bodyEmphasis,
            Typo.callout,
            Typo.subhead,
            Typo.footnote,
            Typo.caption,
            Typo.buttonLabel,
        ]
        XCTAssertEqual(styles.count, 12, "Typo must expose the 10 v1 scaling styles plus the two v2 additions (displayXL, bodyEmphasis)")
    }

    /// The 11th typographic role — the hero numeral — survives as a gallery-only
    /// fixed-size specimen; product surfaces use `heroNumeralFont()`.
    func testHeroNumeralSpecimenExists() {
        let _: Font = Typo.Specimen.heroNumeral
    }

    // MARK: A3 — Space (9 steps, exact values per ui-spec §3)

    func testSpaceStepValuesMatchSpec() {
        XCTAssertEqual(Space.s1, 4)
        XCTAssertEqual(Space.s2, 8)
        XCTAssertEqual(Space.s3, 12)
        XCTAssertEqual(Space.s4, 16)
        XCTAssertEqual(Space.s5, 20)
        XCTAssertEqual(Space.s6, 24)
        XCTAssertEqual(Space.s7, 32)
        XCTAssertEqual(Space.s8, 40)
        XCTAssertEqual(Space.s9, 56)
    }

    // MARK: A3 — Radius (6 steps, exact values per ui-spec §4)

    func testRadiusValuesMatchSpec() {
        XCTAssertEqual(Radius.xs, 8)
        XCTAssertEqual(Radius.sm, 12)
        XCTAssertEqual(Radius.md, 16)
        XCTAssertEqual(Radius.lg, 20)
        XCTAssertEqual(Radius.xl, 28)
        XCTAssertEqual(Radius.full, 999)
    }

    // MARK: v2 Radius intent tokens (redesign-api-contract §2, ui-spec-v2 §4)

    func testRadiusV2IntentTokensMatchSpec() {
        XCTAssertEqual(Radius.card, 24)
        XCTAssertEqual(Radius.control, 20)
        XCTAssertEqual(Radius.chip, 16)
        XCTAssertEqual(Radius.pill, 999)
    }
}
