import SwiftUI

/// 4pt-base spacing scale. Named steps only — no arbitrary values.
///
/// See `docs/ui-spec.md` §3.
public enum Space {
    /// 4 — icon-to-label, badge padding.
    public static let s1: CGFloat = 4
    /// 8 — tight internal grouping.
    public static let s2: CGFloat = 8
    /// 12 — row internal padding.
    public static let s3: CGFloat = 12
    /// 16 — default card padding, control gaps.
    public static let s4: CGFloat = 16
    /// 20 — screen horizontal margin; generous card padding.
    public static let s5: CGFloat = 20
    /// 24 — between related cards.
    public static let s6: CGFloat = 24
    /// 32 — between sections.
    public static let s7: CGFloat = 32
    /// 40 — above bottom-anchored CTA.
    public static let s8: CGFloat = 40
    /// 56 — hero breathing room.
    public static let s9: CGFloat = 56
}

/// SF Symbol sizing convention for the design system.
///
/// One place to reach for the two icon roles that recur across shared controls,
/// so leading symbols and selection glyphs stay the same size everywhere rather
/// than each call site picking a `.system(size:)` literal (`docs/ui-spec-v2.md`
/// §4). Point sizes (paired with a weight at the call site) keep parity with the
/// existing hand-tuned values in `SelectableCard`.
public enum IconSize {
    /// 20 — a leading SF Symbol inside a selectable row/card.
    public static let leadingSymbol: CGFloat = 20
    /// 22 — a trailing selection glyph (the selected checkmark).
    public static let selectionIndicator: CGFloat = 22
}

/// Corner-radius scale. Nested corners step down one token.
///
/// **v2 redesign (`docs/ui-spec-v2.md` §4)** consolidates the radius language to
/// the 16–24 "editorial" band via four intent-named tokens — `card`, `control`,
/// `chip`, `pill`. The original v1 `xs…full` steps are retained **unchanged** as
/// deprecated aliases so every existing screen keeps its exact geometry; new
/// surfaces should reach for the intent tokens.
public enum Radius {
    // MARK: v2 intent tokens (ui-spec-v2 §4)

    /// 24 — cards, sheets, the premium surface radius.
    public static let card: CGFloat = 24
    /// 20 — buttons, inputs, segments and other controls.
    public static let control: CGFloat = 20
    /// 16 — chips and small selectable tiles.
    public static let chip: CGFloat = 16
    /// 999 — capsule / pill.
    public static let pill: CGFloat = 999

    // MARK: v1 aliases (retained; existing screens depend on these exact values)

    /// 8 — badges, pills, chart tooltips.
    public static let xs: CGFloat = 8
    /// 12 — input fields, small chips.
    public static let sm: CGFloat = 12
    /// 16 — default card & button.
    public static let md: CGFloat = 16
    /// 20 — chart card, hero log buttons, sheets.
    public static let lg: CGFloat = 20
    /// 28 — modal sheet top corners.
    public static let xl: CGFloat = 28
    /// 999 — capsule.
    public static let full: CGFloat = 999
}
