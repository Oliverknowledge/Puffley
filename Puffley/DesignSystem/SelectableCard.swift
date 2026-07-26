import SwiftUI

/// A single selectable card (`docs/ui-spec-v2.md` §4). Optional leading SF
/// Symbol, a title and optional subtitle, a trailing checkmark when selected.
///
/// States: **rest** (`surface` + hairline), **selected** (`primaryTint` fill +
/// `selectedBorder` 1.5px + checkmark that scales 0.6→1), **pressed** (0.97
/// scale via `pressable()`), **disabled** (dimmed, non-interactive). Fires a
/// `.selection` haptic on becoming selected. ≥56pt min height, full-width tap
/// target. Motion respects Reduce Motion.
public struct SelectableCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let title: String
    private let subtitle: String?
    private let systemImage: String?
    private let isSelected: Bool
    private let isEnabled: Bool
    private let action: () -> Void

    public init(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        isSelected: Bool,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        Button {
            // Haptic only on a meaningful *new* selection, never on de-select
            // or re-tap of the current choice (§6).
            if !isSelected { PuffleyHaptic.selection.perform() }
            action()
        } label: {
            HStack(spacing: Space.s3) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                        .foregroundStyle(isSelected ? Palette.primary : Palette.inkSecondary)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(title)
                        .font(Typo.headline)
                        .foregroundStyle(Palette.inkPrimary)
                        // At normal sizes keep every label on ONE line and let it
                        // shrink slightly if needed — this stops a long single
                        // word (Confidence, Socialising) from hyphenating
                        // mid-word in the cramped 2-column grid. At accessibility
                        // sizes the text is genuinely large, so allow it to wrap
                        // over several lines instead of shrinking to illegible.
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 1)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Take all the width between the icon and the trailing edge.
                // The checkmark is an overlay (below), not an inline element, so
                // it reserves no width — in the cramped 2-column grid that extra
                // ~36pt is what lets a word like "Confidence" sit on one line
                // instead of hyphenating.
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Space.s4)
            .frame(minHeight: 56)
            .frame(maxWidth: .infinity, alignment: .leading)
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
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: IconSize.selectionIndicator, weight: .semibold))
                        .foregroundStyle(Palette.primary)
                        .padding(Space.s3)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        }
        // A ButtonStyle (not a gesture) owns the press scale so the tap always
        // registers — selection must never be swallowed. `pressable()` remains
        // the general-purpose helper for non-Button surfaces.
        .buttonStyle(PressScaleButtonStyle(reduceMotion: reduceMotion))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(reduceMotion ? nil : Motion.control, value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// Press-scale-only button style (0.97 on press, Reduce-Motion aware). Keeps a
/// `Button`'s reliable tap handling while adding the `Motion.press` squish.
struct PressScaleButtonStyle: ButtonStyle {
    var reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.97 : 1))
            .animation(reduceMotion ? nil : Motion.press, value: configuration.isPressed)
    }
}

#Preview("SelectableCard — states") {
    VStack(spacing: Space.s3) {
        SelectableCard(title: "Steady", subtitle: "About 10% fewer each week.", systemImage: "figure.walk", isSelected: true) {}
        SelectableCard(title: "Gentle", subtitle: "A slow, comfortable taper.", systemImage: "tortoise", isSelected: false) {}
        SelectableCard(title: "Faster", subtitle: "A quicker reduction.", systemImage: "hare", isSelected: false, isEnabled: false) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("SelectableCard — accessibility5") {
    VStack(spacing: Space.s3) {
        SelectableCard(title: "Steady", subtitle: "About 10% fewer each week.", systemImage: "figure.walk", isSelected: true) {}
        SelectableCard(title: "Gentle", subtitle: "A slow, comfortable taper.", systemImage: "tortoise", isSelected: false) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility5)
}
