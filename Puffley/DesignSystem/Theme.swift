import SwiftUI

/// Semantic colour tokens for Puffley.
///
/// Feature code references the semantic name, never the hex. Values are the
/// single source of truth for colour across the app — see `docs/ui-spec.md` §1.
/// Light appearance only for MVP; dark mode is explicitly out of scope (§9.1).
public enum Palette {

    // MARK: Canvas & surface

    /// App background. Warm off-white — never pure white.
    public static let canvas = Color(red: 0xFA / 255, green: 0xF8 / 255, blue: 0xF5 / 255)
    /// Cards, sheets, input fields.
    public static let surface = Color(red: 0xFF / 255, green: 0xFF / 255, blue: 0xFF / 255)
    /// Inset wells, chart plot background, disabled fills.
    public static let surfaceSunken = Color(red: 0xF2 / 255, green: 0xEF / 255, blue: 0xEA / 255)
    /// 1px card borders and dividers.
    public static let hairline = Color(red: 0xE7 / 255, green: 0xE2 / 255, blue: 0xDA / 255)

    // MARK: Ink

    /// Headings, hero numerals, body.
    public static let inkPrimary = Color(red: 0x1C / 255, green: 0x1B / 255, blue: 0x19 / 255)
    /// Supporting copy, labels.
    public static let inkSecondary = Color(red: 0x5C / 255, green: 0x57 / 255, blue: 0x4F / 255)
    /// Captions, axis labels, placeholders.
    public static let inkTertiary = Color(red: 0x6E / 255, green: 0x68 / 255, blue: 0x5E / 255)
    /// Labels on filled primary.
    public static let inkOnColor = Color(red: 0xFF / 255, green: 0xFF / 255, blue: 0xFF / 255)

    // MARK: Brand

    /// Primary buttons, active states, text on light.
    public static let primary = Color(red: 0x17 / 255, green: 0x72 / 255, blue: 0x6A / 255)
    /// Chart actual-use line, large fills, selected borders.
    public static let primaryBright = Color(red: 0x2A / 255, green: 0xA7 / 255, blue: 0x9A / 255)
    /// Selected row background, subtle badges.
    public static let primaryTint = Color(red: 0xE6 / 255, green: 0xF2 / 255, blue: 0xF0 / 255)
    /// Pressed state.
    public static let primaryPressed = Color(red: 0x12 / 255, green: 0x5B / 255, blue: 0x55 / 255)

    // MARK: Accent

    /// Mascot warmth, craving/delay channel, sparing highlight.
    public static let accent = Color(red: 0xE9 / 255, green: 0x92 / 255, blue: 0x5E / 255)
    /// Delay-timer background wash.
    public static let accentTint = Color(red: 0xFD / 255, green: 0xF0 / 255, blue: 0xE6 / 255)

    /// Label colour for content sitting on `accentTint` surfaces (the craving
    /// channel). Added in Phase 1 integration: `ui-spec.md` §5 specified this
    /// value as a literal hex with no matching token, which forced a private
    /// single-use constant in `CravingButton` and violated §1's rule that
    /// feature code references semantic names, never hex.
    public static let accentInk = Color(red: 0x8A / 255, green: 0x4A / 255, blue: 0x1F / 255)

    // MARK: Semantic outcome — no punitive red anywhere in an outcome path

    /// Under target. Same as `primary` — success is quiet, not a different loud colour.
    public static let outcomeGood = Color(red: 0x17 / 255, green: 0x72 / 255, blue: 0x6A / 255)
    /// Over target. Warm clay-grey: legible, unmistakably not alarm.
    public static let outcomeOver = Color(red: 0x7C / 255, green: 0x67 / 255, blue: 0x54 / 255)
    /// No data / not logged.
    public static let outcomeNeutral = Color(red: 0x8E / 255, green: 0x87 / 255, blue: 0x7C / 255)
    /// Irreversible data actions ONLY (e.g. delete all data). Never for consumption outcomes.
    public static let destructive = Color(red: 0xB4 / 255, green: 0x50 / 255, blue: 0x3C / 255)

    // MARK: Redesign v2 additions (ui-spec-v2 §2)

    /// Near-invisible black wash for the fixed-CTA top hairline/blur edge and
    /// the subtle upward fade above `BottomCTABar` (`ui-spec-v2.md` §2, §5).
    /// Black at 4% — content reads as floating over a soft edge, never a bar.
    public static let scrim = Color.black.opacity(0.04)

    /// Border colour for a selected control. A named alias of `primary` so
    /// call sites read intent ("selected") rather than a brand name
    /// (`ui-spec-v2.md` §2, §4 — selectable cards get a `primary` 1.5px border).
    public static let selectedBorder = primary
}
