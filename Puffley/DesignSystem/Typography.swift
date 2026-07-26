import SwiftUI

/// Semantic type scale for Puffley.
///
/// **Display voice (atmospheric redesign):** editorial headlines and hero titles
/// use the *system serif* (New York) — `design: .serif`. No iOS wellness app uses
/// a serif, so it reads as considered and human, matching Puffley's careful copy.
/// It is a system font (nothing bundled, no licence), and every style stays a
/// `Font.system(_:design:weight:)` so **Dynamic Type is fully preserved**. The
/// serif is deliberately *restrained*: only `display`, `displayXL`, and `title1`.
/// Numerals stay SF Rounded (friendly, monospaced); card titles, rows, buttons,
/// captions, and body stay Rounded / SF Text exactly as before.
///
/// SF Pro Rounded for numerals and buttons; SF Pro Text for body and long copy.
/// Values are the single source of truth — see `docs/ui-spec.md` §2 and
/// `docs/atmospheric-redesign-contract.md` §2.2.
///
/// **Dynamic Type.** Every style is anchored to a `Font.TextStyle` via
/// `Font.system(_:design:weight:)`, so it scales with the user's content-size
/// setting up to accessibility sizes. The anchor text styles were chosen so the
/// *default*-size point values match the ui-spec sizes exactly (largeTitle 34,
/// title 28, title2 22, headline 17, body 17, callout 16, subheadline 15,
/// footnote 13, caption 12), which preserves the intended visual hierarchy at
/// the default size while gaining full scaling above it.
///
/// The decorative hero numeral has no text style large enough to anchor to, so
/// it is provided as `heroNumeralFont()` — a `@ScaledMetric` modifier that
/// scales a 64pt base relative to `.largeTitle` within a documented, capped
/// range (see `HeroNumeralModifier`).
public enum Typo {

    /// Serif Semibold 34. Screen hero titles. (largeTitle)
    public static let display: Font = .system(.largeTitle, design: .serif, weight: .semibold)
    /// Rounded Bold, editorial onboarding headings ("How much do you vape
    /// now?"). (largeTitle) — `docs/ui-spec-v2.md` §3.
    ///
    /// The spec target is ~40pt. `.largeTitle` (34 at default size) is the
    /// largest built-in text style, and it is the only way to keep a *system*
    /// `Font` that scales with Dynamic Type (a fixed `.system(size: 40)` would
    /// reintroduce the v1 non-scaling regression — the same reason the 64pt
    /// hero numeral is a capped `@ScaledMetric` modifier, not a `Font`). So
    /// `displayXL` anchors to `.largeTitle` and earns its extra prominence at
    /// the call site through leading alignment, multi-line editorial layout,
    /// and generous surrounding whitespace (§3, §5).
    public static let displayXL: Font = .system(.largeTitle, design: .serif, weight: .semibold)
    /// Serif Semibold 28. Section heads / editorial headlines. (title)
    public static let title1: Font = .system(.title, design: .serif, weight: .semibold)
    /// Rounded Semibold 22. Card titles. (title2)
    public static let title2: Font = .system(.title2, design: .rounded, weight: .semibold)
    /// Text Semibold 17. Row titles, emphasis. (headline is inherently semibold)
    public static let headline: Font = .system(.headline, design: .default)
    /// Text Regular 17. Primary copy, speech bubbles. (body)
    public static let body: Font = .system(.body, design: .default)
    /// Text Medium 17. Lead paragraphs under editorial headings. (body)
    /// `docs/ui-spec-v2.md` §3 — sits between `body` (regular) and `headline`
    /// (semibold) for the one supporting line beneath a `displayXL` heading.
    public static let bodyEmphasis: Font = .system(.body, design: .default, weight: .medium)
    /// Text Regular 16. Secondary copy. (callout)
    public static let callout: Font = .system(.callout, design: .default)
    /// Text Medium 15. Labels above values. (subheadline)
    public static let subhead: Font = .system(.subheadline, design: .default, weight: .medium)
    /// Text Regular 13. Captions, chart axes. (footnote)
    public static let footnote: Font = .system(.footnote, design: .default)
    /// Rounded Medium 12. Badges, pills. (caption)
    public static let caption: Font = .system(.caption, design: .rounded, weight: .medium)
    /// Rounded Semibold 17. All buttons. Sentence case, never ALL CAPS.
    /// (headline — inherently semibold 17)
    public static let buttonLabel: Font = .system(.headline, design: .rounded)

    /// Non-scaling specimen fonts for the component gallery only, so the gallery
    /// can show fixed reference sizes side by side. **Not for product use** —
    /// product surfaces must use the scaling styles above or `heroNumeralFont()`.
    enum Specimen {
        static let heroNumeral: Font = .system(size: 64, weight: .bold, design: .rounded)
    }
}

/// Applies the decorative hero numeral treatment (`docs/ui-spec.md` §2): a
/// Rounded Bold numeral, monospaced so digits don't jitter, that scales with
/// Dynamic Type from a 64pt base relative to `.largeTitle`.
///
/// Scaling is deliberately **constrained**: the raw scaled size is capped at
/// `maxSize` (96pt, ≈1.5× the base) and `minimumScaleFactor` lets a wide value
/// shrink to fit its container rather than overflow. A single dominant number
/// (Today's count, the countdown, the baseline field) therefore grows for
/// low-vision users without ever forcing horizontal overflow on small devices.
public struct HeroNumeralModifier: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 64
    private let maxSize: CGFloat = 96

    public func body(content: Content) -> some View {
        content
            .font(.system(size: min(size, maxSize), weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }
}

public extension View {
    /// Renders the receiver as the decorative hero numeral. Includes
    /// `monospacedDigit()`, `lineLimit(1)`, and a fit-to-width safety net — do
    /// not add a separate `.monospacedDigit()`. See `HeroNumeralModifier`.
    func heroNumeralFont() -> some View { modifier(HeroNumeralModifier()) }
}
