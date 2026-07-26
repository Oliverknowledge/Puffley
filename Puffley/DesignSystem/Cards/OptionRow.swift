import SwiftUI

/// Selectable option row (onboarding pace, etc). `surface`, `Radius.chip`,
/// 1pt `hairline`, min-height 64, padding `space4`.
///
/// Selected: `primaryTint` fill + 1.5pt `selectedBorder` + a `primary`
/// checkmark that scales in. Shares the v2 interaction language with
/// `SelectableCard` — press scale (0.97), `.selection` haptic on a *new*
/// selection, and a `Motion.control` selection cross-fade, all
/// Reduce-Motion-aware.
///
/// See `docs/ui-spec-v2.md` §4, `docs/phase-1-api-contract.md` §A5.
public struct OptionRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let title: String
    private let subtitle: String?
    private let isSelected: Bool
    private let action: () -> Void

    public init(title: String, subtitle: String? = nil, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button {
            // Haptic only on a meaningful *new* selection, never on a re-tap of
            // the current choice (§6) — matches `SelectableCard`.
            if !isSelected { PuffleyHaptic.selection.perform() }
            action()
        } label: {
            HStack(spacing: Space.s3) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(title)
                        .font(Typo.headline)
                        .foregroundStyle(Palette.inkPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                Spacer(minLength: Space.s2)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: IconSize.selectionIndicator, weight: .semibold))
                        .foregroundStyle(Palette.primary)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
            .padding(Space.s4)
            .frame(minHeight: 64)
            .background(
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .fill(isSelected ? Palette.primaryTint : Palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .strokeBorder(
                        isSelected ? Palette.selectedBorder : Palette.hairline,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        }
        // A ButtonStyle (not a gesture) owns the press scale so the tap always
        // registers — selection must never be swallowed.
        .buttonStyle(PressScaleButtonStyle(reduceMotion: reduceMotion))
        .animation(reduceMotion ? nil : Motion.control, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

#Preview("OptionRow — unselected") {
    OptionRow(title: "Gentle", subtitle: "A slow, comfortable taper.", isSelected: false) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("OptionRow — selected") {
    OptionRow(title: "Steady", subtitle: "A balanced, even pace.", isSelected: true) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("OptionRow — no subtitle") {
    OptionRow(title: "Faster", isSelected: false) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("OptionRow — group") {
    VStack(spacing: Space.s3) {
        OptionRow(title: "Gentle", subtitle: "A slow, comfortable taper.", isSelected: false) {}
        OptionRow(title: "Steady", subtitle: "A balanced, even pace.", isSelected: true) {}
        OptionRow(title: "Faster", subtitle: "A quicker reduction.", isSelected: false) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
