import SwiftUI

/// A scrollable, sectioned catalogue of every Phase 1 design-system
/// component, in every meaningful visual state.
///
/// Renders only the real, integrated components from `DesignSystem/` —
/// no stubs, no app state, no persistence, no navigation. This is the
/// visual conformance surface for `docs/phase-1-api-contract.md` §C1:
/// every button style in enabled/disabled, every card style, both
/// `EstimateBadge` states, every `OnboardingProgressBar` step, all four
/// mascot states side by side, and the full `Palette` / `Typo` scales.
///
/// See `docs/phase-1-api-contract.md` §C1, `docs/ui-spec.md` §1–7.
public struct ComponentGallery: View {

    public init() {}

    // Demo state for the interactive v2 components.
    @State private var galleryPace: GalleryPace = .steady
    @State private var galleryContexts: Set<GalleryContext> = [GalleryContext.demo[1]]
    @State private var numberText: String = "42"
    @FocusState private var numberFocused: Bool

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s7) {
                colourSection
                typographySection
                spacingSection
                radiusSection
                buttonsSection
                cardsSection
                selectableCardSection
                segmentedCardGroupSection
                multiSelectGridSection
                largeNumberFieldSection
                projectionSection
                estimateBadgeSection
                progressBarSection
                mascotSection
            }
            .padding(.horizontal, Space.s5)
            .padding(.vertical, Space.s6)
        }
        .background(Palette.canvas)
    }

    // MARK: - Colour

    private var colourSection: some View {
        GallerySection(title: "Colour", subtitle: "Palette — 21 tokens") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s3)], spacing: Space.s3) {
                ForEach(Self.paletteTokens, id: \.name) { token in
                    ColorSwatch(name: token.name, color: token.color)
                }
            }
        }
    }

    private static let paletteTokens: [(name: String, color: Color)] = [
        ("canvas", Palette.canvas),
        ("surface", Palette.surface),
        ("surfaceSunken", Palette.surfaceSunken),
        ("hairline", Palette.hairline),
        ("inkPrimary", Palette.inkPrimary),
        ("inkSecondary", Palette.inkSecondary),
        ("inkTertiary", Palette.inkTertiary),
        ("inkOnColor", Palette.inkOnColor),
        ("primary", Palette.primary),
        ("primaryBright", Palette.primaryBright),
        ("primaryTint", Palette.primaryTint),
        ("primaryPressed", Palette.primaryPressed),
        ("accent", Palette.accent),
        ("accentTint", Palette.accentTint),
        ("accentInk", Palette.accentInk),
        ("outcomeGood", Palette.outcomeGood),
        ("outcomeOver", Palette.outcomeOver),
        ("outcomeNeutral", Palette.outcomeNeutral),
        ("destructive", Palette.destructive),
        ("scrim", Palette.scrim),
        ("selectedBorder", Palette.selectedBorder),
    ]

    // MARK: - Typography

    private var typographySection: some View {
        GallerySection(title: "Typography", subtitle: "Typo — 13 styles") {
            VStack(alignment: .leading, spacing: Space.s3) {
                ForEach(Self.typoStyles, id: \.name) { style in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        // The style name IS the sample text, rendered at the
                        // style's own size — heroNumeral (64pt) and display
                        // (34pt) can otherwise be wider than the screen.
                        // lineLimit + minimumScaleFactor shrink the glyphs
                        // to fit the available width instead of forcing the
                        // enclosing ScrollView wider (which centre-clips
                        // every section, not just this one).
                        Text(style.name)
                            .font(style.font)
                            .foregroundStyle(Palette.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(style.name)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                }
            }
        }
    }

    private static let typoStyles: [(name: String, font: Font)] = [
        ("heroNumeral", Typo.Specimen.heroNumeral),
        ("displayXL", Typo.displayXL),
        ("display", Typo.display),
        ("title1", Typo.title1),
        ("title2", Typo.title2),
        ("headline", Typo.headline),
        ("body", Typo.body),
        ("bodyEmphasis", Typo.bodyEmphasis),
        ("callout", Typo.callout),
        ("subhead", Typo.subhead),
        ("footnote", Typo.footnote),
        ("caption", Typo.caption),
        ("buttonLabel", Typo.buttonLabel),
    ]

    // MARK: - Spacing & radius

    private var spacingSection: some View {
        GallerySection(title: "Spacing", subtitle: "Space — s1…s9") {
            VStack(alignment: .leading, spacing: Space.s2) {
                ForEach(Self.spaceSteps, id: \.name) { step in
                    HStack(spacing: Space.s3) {
                        Text(step.name)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 32, alignment: .leading)
                        Rectangle()
                            .fill(Palette.primaryBright)
                            .frame(width: step.value, height: 12)
                        Text("\(Int(step.value))pt")
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                }
            }
        }
    }

    private static let spaceSteps: [(name: String, value: CGFloat)] = [
        ("s1", Space.s1), ("s2", Space.s2), ("s3", Space.s3),
        ("s4", Space.s4), ("s5", Space.s5), ("s6", Space.s6),
        ("s7", Space.s7), ("s8", Space.s8), ("s9", Space.s9),
    ]

    private var radiusSection: some View {
        GallerySection(title: "Radius", subtitle: "Radius — v2 intent tokens + v1 aliases") {
            // Six fixed-width (56pt) swatches in a plain HStack overflow a
            // 402pt-wide screen once the s4 (16pt) gaps and s5 (20pt)
            // margins are added (336 + 80 + 40 = 456pt). An adaptive grid
            // reflows to as many columns as actually fit instead.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: Space.s4)], alignment: .leading, spacing: Space.s3) {
                ForEach(Self.radiusSteps, id: \.name) { step in
                    VStack(spacing: Space.s1) {
                        RoundedRectangle(cornerRadius: min(step.value, 32), style: .continuous)
                            .fill(Palette.primaryTint)
                            .overlay(
                                RoundedRectangle(cornerRadius: min(step.value, 32), style: .continuous)
                                    .strokeBorder(Palette.primaryBright, lineWidth: 1.5)
                            )
                            .frame(width: 56, height: 56)
                        Text(step.name)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
        }
    }

    private static let radiusSteps: [(name: String, value: CGFloat)] = [
        ("card", Radius.card), ("control", Radius.control), ("chip", Radius.chip), ("pill", Radius.pill),
        ("xs", Radius.xs), ("sm", Radius.sm), ("md", Radius.md),
        ("lg", Radius.lg), ("xl", Radius.xl), ("full", Radius.full),
    ]

    // MARK: - Buttons

    private var buttonsSection: some View {
        GallerySection(title: "Buttons", subtitle: "All six styles, enabled & disabled") {
            VStack(alignment: .leading, spacing: Space.s5) {
                VStack(spacing: Space.s3) {
                    PrimaryButton("Continue") {}
                    PrimaryButton("Continue", isEnabled: false) {}
                }
                VStack(spacing: Space.s3) {
                    SecondaryButton("I'll set this later") {}
                    SecondaryButton("I'll set this later", isEnabled: false) {}
                }
                VStack(spacing: Space.s3) {
                    TertiaryButton("How this works") {}
                    TertiaryButton("How this works", isEnabled: false) {}
                }
                HStack(spacing: Space.s4) {
                    LogButton(kind: .increment, title: "+1") {}
                    LogButton(kind: .batch, title: "+5") {}
                }
                CravingButton("I'm having a craving") {}
                DestructiveButton("Delete all data") {}
            }
        }
    }

    // MARK: - Cards

    private var cardsSection: some View {
        GallerySection(title: "Cards", subtitle: "BaseCard, StatTile, OptionRow, SpeechBubble") {
            VStack(alignment: .leading, spacing: Space.s5) {
                BaseCard {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("Card title")
                            .font(Typo.title2)
                            .foregroundStyle(Palette.inkPrimary)
                        Text("Supporting copy that lives inside the default card surface.")
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }

                // StatTile has no intrinsic max-width of its own; wrapping
                // each in .frame(maxWidth: .infinity) guarantees the pair
                // splits the HStack's available width evenly rather than
                // sizing to (and potentially exceeding) their text content.
                HStack(spacing: Space.s4) {
                    StatTile(label: "Today", value: "~12", context: "of 15 target", delta: "-18%")
                        .frame(maxWidth: .infinity)
                    StatTile(label: "Cravings delayed", value: "4")
                        .frame(maxWidth: .infinity)
                }

                VStack(spacing: Space.s3) {
                    OptionRow(title: "Gentle", subtitle: "A slow, comfortable taper.", isSelected: false) {}
                    OptionRow(title: "Steady", subtitle: "A balanced, even pace.", isSelected: true) {}
                }

                SpeechBubble("How did today go?")
            }
        }
    }

    // MARK: - SelectableCard

    private var selectableCardSection: some View {
        GallerySection(title: "SelectableCard", subtitle: "rest · selected · disabled") {
            VStack(spacing: Space.s3) {
                SelectableCard(title: "Health", subtitle: "Breathe easier.", systemImage: "heart", isSelected: true) {}
                SelectableCard(title: "Money", subtitle: "Keep more of it.", systemImage: "banknote", isSelected: false) {}
                SelectableCard(title: "Freedom", systemImage: "bird", isSelected: false, isEnabled: false) {}
            }
        }
    }

    // MARK: - SegmentedCardGroup

    private var segmentedCardGroupSection: some View {
        GallerySection(title: "SegmentedCardGroup", subtitle: "Single-select pace") {
            SegmentedCardGroup(
                options: GalleryPace.allCases,
                selection: $galleryPace,
                title: \.title,
                subtitle: \.subtitle
            )
        }
    }

    // MARK: - MultiSelectGrid

    private var multiSelectGridSection: some View {
        GallerySection(title: "MultiSelectGrid", subtitle: "2-col, multi-select") {
            MultiSelectGrid(
                options: GalleryContext.demo,
                selection: $galleryContexts,
                title: \.title,
                systemImage: { $0.symbol }
            )
        }
    }

    // MARK: - LargeNumberField

    private var largeNumberFieldSection: some View {
        GallerySection(title: "LargeNumberField", subtitle: "Baseline entry, number pad") {
            LargeNumberField(text: $numberText, placeholder: "0",
                             fieldLabel: "Puffs a day", isFocused: $numberFocused)
        }
    }

    // MARK: - Projection

    private var projectionSection: some View {
        GallerySection(title: "Projection & CTA bar", subtitle: "Count-up (Reduce Motion → jump) · BottomCTABar") {
            VStack(alignment: .leading, spacing: Space.s5) {
                ProjectionNumber(value: 21_900, unit: "puffs a year")
                StatReveal(label: "Projected in 4 weeks", value: 39, unit: "a day", footnote: "If you keep to a steady pace.")
                BottomCTABar(primaryTitle: "Continue") {
                    TertiaryButton("Maybe later") {}
                }
            }
        }
    }

    // MARK: - EstimateBadge

    private var estimateBadgeSection: some View {
        GallerySection(title: "EstimateBadge", subtitle: "isEstimate: true vs false") {
            HStack(alignment: .top, spacing: Space.s6) {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("true").font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                    EstimateBadge(isEstimate: true)
                }
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("false — renders nothing").font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                    EstimateBadge(isEstimate: false)
                }
            }
        }
    }

    // MARK: - OnboardingProgressBar

    private var progressBarSection: some View {
        GallerySection(title: "OnboardingProgressBar", subtitle: "Segmented, steps 1…6 of 6") {
            VStack(alignment: .leading, spacing: Space.s4) {
                OnboardingProgressBar(step: 1, of: 6)
                OnboardingProgressBar(step: 3, of: 6)
                OnboardingProgressBar(step: 6, of: 6)
            }
        }
    }

    // MARK: - Mascot

    private var mascotSection: some View {
        GallerySection(title: "Mascot", subtitle: "All four states, on Palette.canvas") {
            VStack(alignment: .leading, spacing: Space.s5) {
                mascotRow(label: "Size 120", size: 120)
                mascotRow(label: "Size 72", size: 72)
                loadStageRow
            }
        }
    }

    /// The six Today load stages, stacked so the shared baseline and the
    /// growth between stages are both visible at a glance — the two
    /// properties a re-export of these assets could quietly break.
    private var loadStageRow: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Load stages (Today)")
                .font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
            VStack(spacing: 0) {
                ForEach(PuffleyLoadStage.allCases, id: \.self) { stage in
                    HStack(spacing: Space.s3) {
                        PuffleyLoadMascot(stage, width: 140)
                        Text("\(stage.rawValue)")
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
        }
    }

    /// Four mascot states at `size`, wrapped in an adaptive grid rather
    /// than a fixed HStack. Four states at the default 120pt size alone
    /// (4 × 120 = 480pt) already exceed a 402pt-wide phone before gaps or
    /// margins are even added, so a single fixed row cannot fit — the
    /// grid reflows to as many columns as the screen actually has room
    /// for (2 at size 120, comfortably 4 at size 72) while keeping every
    /// state visible at identical size, as the contract requires.
    private func mascotRow(label: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(label).font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size), spacing: Space.s4)], alignment: .leading, spacing: Space.s4) {
                ForEach(PuffleyMascotState.allCases, id: \.self) { state in
                    VStack(spacing: Space.s1) {
                        PuffleyMascot(state, size: size)
                        Text(state.rawValue)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
        }
    }
}

// MARK: - Private gallery-only chrome

/// A titled section with `canvas`-neutral chrome. Internal to the gallery —
/// not part of the frozen public API.
private struct GallerySection<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title)
                    .font(Typo.title1)
                    .foregroundStyle(Palette.inkPrimary)
                Text(subtitle)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
            }
            content()
            Rectangle()
                .fill(Palette.hairline)
                .frame(height: 1)
        }
    }
}

/// A single labelled colour swatch. Internal to the gallery.
private struct ColorSwatch: View {
    let name: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .fill(color)
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
                .frame(height: 48)
            Text(name)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
    }
}

// MARK: - Gallery-only demo option types

/// Single-select demo options for `SegmentedCardGroup`. Gallery-only.
private enum GalleryPace: String, CaseIterable, Hashable {
    case gentle, steady, faster
    var title: String { rawValue.capitalized }
    var subtitle: String {
        switch self {
        case .gentle: return "About 5% fewer each week."
        case .steady: return "About 10% fewer each week."
        case .faster: return "About 15% fewer each week."
        }
    }
}

/// Multi-select demo options for `MultiSelectGrid`. Gallery-only.
private struct GalleryContext: Identifiable, Hashable {
    let id: Int
    let title: String
    let symbol: String

    static let demo: [GalleryContext] = [
        GalleryContext(id: 0, title: "Mornings", symbol: "sunrise"),
        GalleryContext(id: 1, title: "After meals", symbol: "fork.knife"),
        GalleryContext(id: 2, title: "Work/study", symbol: "desktopcomputer"),
        GalleryContext(id: 3, title: "Socialising", symbol: "person.2"),
        GalleryContext(id: 4, title: "Boredom", symbol: "hourglass"),
        GalleryContext(id: 5, title: "Stress", symbol: "bolt.heart"),
    ]
}

#Preview("ComponentGallery") {
    ComponentGallery()
}

#Preview("ComponentGallery — dynamic type XXL") {
    ComponentGallery()
        .environment(\.sizeCategory, .accessibilityExtraExtraExtraLarge)
}
