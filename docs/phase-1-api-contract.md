# Phase 1 — Frozen Public API Contract

**Status:** FROZEN, with one recorded amendment (below).

**Amendment 1 — `Palette.accentInk` added (Phase 1 integration, orchestrator).** `ui-spec.md` §5 specified the craving-button label as a literal `#8A4A1F` with no corresponding token, which forced Agent A into a private single-use hex constant and broke §1's rule that feature code references semantic names, never hex. Agent A correctly reported this rather than extending the frozen contract itself. `Palette` is therefore **19 tokens**, not 18. Any test asserting a count of 18 must be updated.
**Purpose:** Agent C writes the component gallery and tests against components Agents A and B have not written yet. This document is the interface they meet at. It is authoritative: if an implementation disagrees with this file, the implementation is wrong.
**Change control:** only the orchestrator may amend this file, and only by notifying all three agents. No agent may deviate unilaterally.

Source of truth for values: `docs/ui-spec.md` §1–4. This document fixes the **names and signatures**; the UI spec fixes the **values**.

---

## Conventions

- Swift 6 language mode. All SwiftUI views are implicitly `@MainActor`.
- Namespacing is via caseless `enum`s. No global constants, no `Color.canvas`-style extensions on system types (they collide silently across agents).
- Every component takes its content via initializer parameters, not environment, so the gallery can render all states without app state.
- No component reads app state, `@Environment` beyond system values, or persistence. Phase 1 components are pure presentation.

---

## Agent A — Design system

### A1. Colour — `Palette`

```swift
public enum Palette {
    // Canvas & surface
    public static let canvas: Color
    public static let surface: Color
    public static let surfaceSunken: Color
    public static let hairline: Color

    // Ink
    public static let inkPrimary: Color
    public static let inkSecondary: Color
    public static let inkTertiary: Color
    public static let inkOnColor: Color

    // Brand
    public static let primary: Color
    public static let primaryBright: Color
    public static let primaryTint: Color
    public static let primaryPressed: Color

    // Accent
    public static let accent: Color
    public static let accentTint: Color
    public static let accentInk: Color     // AMENDED in Phase 1 integration — see note

    // Semantic outcome — no punitive red
    public static let outcomeGood: Color
    public static let outcomeOver: Color
    public static let outcomeNeutral: Color
    public static let destructive: Color   // irreversible data actions ONLY
}
```

### A2. Typography — `Typo`

```swift
public enum Typo {
    public static let display: Font       // Rounded Bold 34    — .largeTitle
    public static let title1: Font        // Rounded Semibold 28 — .title
    public static let title2: Font        // Rounded Semibold 22 — .title2
    public static let headline: Font      // Text Semibold 17    — .headline
    public static let body: Font          // Text Regular 17     — .body
    public static let callout: Font       // Text Regular 16     — .callout
    public static let subhead: Font       // Text Medium 15      — .subheadline
    public static let footnote: Font      // Text Regular 13     — .footnote
    public static let caption: Font       // Rounded Medium 12   — .caption
    public static let buttonLabel: Font   // Rounded Semibold 17 — .headline
}

// Decorative hero numeral (Rounded Bold 64 base). No text style is 64pt, so
// it is a modifier, not a `Font`, and carries its own monospacedDigit + fit:
extension View { func heroNumeralFont() -> some View }
```

Every style is a **text-style-anchored** system font via `Font.system(_:design:weight:)` (anchors noted above), so all are genuinely Dynamic Type responsive; the anchors were picked so default-size point values match `docs/ui-spec.md` §2 exactly. Fixed-size `Font.system(size:)` is **prohibited** in product code — the sole exception is `Typo.Specimen.heroNumeral`, a non-scaling reference font used only by the component gallery. `heroNumeral` is applied via `heroNumeralFont()` (`@ScaledMetric` relative to `.largeTitle`, capped at 96pt with `minimumScaleFactor`). Values live in `docs/ui-spec.md` §2.

### A3. Spacing & radius — `Space`, `Radius`

```swift
public enum Space {
    public static let s1: CGFloat   // 4
    public static let s2: CGFloat   // 8
    public static let s3: CGFloat   // 12
    public static let s4: CGFloat   // 16
    public static let s5: CGFloat   // 20  — screen horizontal margin
    public static let s6: CGFloat   // 24
    public static let s7: CGFloat   // 32
    public static let s8: CGFloat   // 40
    public static let s9: CGFloat   // 56
}

public enum Radius {
    public static let xs: CGFloat    // 8
    public static let sm: CGFloat    // 12
    public static let md: CGFloat    // 16  — default card & button
    public static let lg: CGFloat    // 20
    public static let xl: CGFloat    // 28
    public static let full: CGFloat  // 999 — capsule
}
```

### A4. Buttons

```swift
public struct PrimaryButton: View {
    public init(_ title: String, isEnabled: Bool = true, action: @escaping () -> Void)
}

public struct SecondaryButton: View {
    public init(_ title: String, isEnabled: Bool = true, action: @escaping () -> Void)
}

public struct TertiaryButton: View {
    public init(_ title: String, isEnabled: Bool = true, action: @escaping () -> Void)
}

public enum LogButtonKind { case increment, batch }   // +1 filled, +5 tinted

public struct LogButton: View {
    public init(kind: LogButtonKind, title: String, action: @escaping () -> Void)
}

public struct CravingButton: View {
    public init(_ title: String, action: @escaping () -> Void)
}

public struct DestructiveButton: View {
    public init(_ title: String, action: @escaping () -> Void)
}
```

Heights: standard 56, `LogButton` 72, `TertiaryButton` 44. Labels are **sentence case**. Press state scales to 0.97. No "ledge" shadow.

### A5. Cards

```swift
public struct BaseCard<Content: View>: View {
    public init(@ViewBuilder content: () -> Content)
}

public struct StatTile: View {
    public init(label: String, value: String, context: String? = nil, delta: String? = nil)
}

public struct OptionRow: View {
    public init(title: String, subtitle: String? = nil, isSelected: Bool, action: @escaping () -> Void)
}

public struct SpeechBubble: View {
    public init(_ text: String)   // max ~70 chars / 2 lines
}
```

### A6. Badge & progress

```swift
public struct EstimateBadge: View {
    public init(isEstimate: Bool)   // renders nothing when false
}

public struct OnboardingProgressBar: View {
    public init(step: Int, of total: Int)   // 4pt, capsule
}
```

`EstimateBadge` is the **single render site** for the `~` / hollow treatment.

---

## Agent B — Mascot

### B1. State

```swift
public enum PuffleyMascotState: String, CaseIterable, Sendable {
    case neutral, attentive, settled, resting
}
```

`CaseIterable` is required — the gallery iterates `allCases`.
`rawValue` must equal the lowercase state name; the asset name is derived as `"Mascot" + rawValue.capitalized` (→ `MascotNeutral`, `MascotAttentive`, `MascotSettled`, `MascotResting`).

### B2. Component

```swift
public struct PuffleyMascot: View {
    public init(_ state: PuffleyMascotState, size: CGFloat = 120)
}
```

Binding rules (enforced by review, not by the type system):

| State | Used when |
|---|---|
| `neutral` | Onboarding; ordinary static screens |
| `attentive` | Craving flow; delay-timer entry |
| `settled` | Onboarding complete; reflection complete; improving 7-day trend |
| `resting` | Breathing timer; calm evening states |

Hard requirements:
- Applies `.accessibilityHidden(true)` **inside** the component.
- Cross-fades ~300ms on state change. No other animation.
- Is the **only** call site referencing a mascot asset name.

---

## Agent C — Gallery & validation

### C1. Gallery

```swift
public struct ComponentGallery: View {
    public init()
}
```

Must render, without app state: every button style in default/disabled; every card style; `EstimateBadge` both ways; `OnboardingProgressBar` at each step; **all four mascot states side by side at identical size**; the full `Palette` and `Typo` scales.

### C2. Ownership boundaries

Agent C **reads** A's and B's APIs and **writes** only `ComponentGallery.swift`, fixtures, and `PuffleyTests/**`. C may not modify any file in `DesignSystem/` outside `ComponentGallery.swift`.

---

## File ownership (authoritative)

| Path | Owner |
|---|---|
| `Puffley/DesignSystem/Theme.swift` (`Palette`) | A |
| `Puffley/DesignSystem/Typography.swift` (`Typo`) | A |
| `Puffley/DesignSystem/Spacing.swift` (`Space`, `Radius`) | A |
| `Puffley/DesignSystem/Buttons/*.swift` | A |
| `Puffley/DesignSystem/Cards/*.swift` | A |
| `Puffley/DesignSystem/EstimateBadge.swift` | A |
| `Puffley/DesignSystem/OnboardingProgressBar.swift` | A |
| `Puffley/DesignSystem/Mascot/PuffleyMascot.swift` | B |
| `Puffley/DesignSystem/Mascot/PuffleyMascotState.swift` | B |
| `Puffley/Assets.xcassets/Mascot/**` | B |
| `Puffley/DesignSystem/ComponentGallery.swift` | C |
| `PuffleyTests/**` | C |
| `Puffley/PuffleyApp.swift` | orchestrator |
| `Puffley/Assets.xcassets/Contents.json` (root) | orchestrator |
| `Puffley.xcodeproj/**` | orchestrator |

**No agent creates a file outside its owned paths.** Because file-system synchronized groups are verified working, no agent needs to touch `project.pbxproj` for any reason.

---

## Compilation gate

At integration, the following must hold:

1. `xcodebuild build` succeeds for scheme `Puffley`.
2. `xcodebuild test` succeeds.
3. `grep -rn "MascotNeutral\|MascotAttentive\|MascotSettled\|MascotResting" Puffley --include=*.swift` returns hits **only** in `PuffleyMascot.swift`.
4. `git diff --stat` on each agent branch touches only that agent's owned paths.
5. `project.pbxproj` is byte-identical across all three agent branches.
