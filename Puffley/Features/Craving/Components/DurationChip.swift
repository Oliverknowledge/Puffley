import SwiftUI

/// A single duration option in the craving delay picker. Capsule shape on
/// the accent channel — deliberately distinct from `OptionRow`'s
/// primary-channel selection treatment, per `docs/phase-6-api-contract.md`
/// ("accent/accentTint channel").
///
/// Selected: `accentTint` fill + 2pt `accent` border + `accentInk` label.
/// Unselected: `surface` fill + 1.5pt `hairline` border + `inkSecondary` label.
struct DurationChip: View {
    let duration: DelayDuration
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            // Light haptic only on a meaningful selection change — never when
            // re-tapping the already-selected chip (`docs/ui-spec-v2.md` §6).
            if !isSelected { PuffleyHaptic.selection.perform() }
            action()
        } label: {
            Text("\(duration.minutes) min")
                .font(Typo.buttonLabel)
                .foregroundStyle(isSelected ? Palette.accentInk : Palette.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 52)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? Palette.accentTint : Palette.surface)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isSelected ? Palette.accent : Palette.hairline, lineWidth: isSelected ? 2 : 1.5)
                )
        }
        .buttonStyle(.plain)
        // v2 press feedback (scale 0.97), Reduce-Motion aware (`ui-spec-v2` §6).
        .pressable()
        .animation(Motion.selection, value: isSelected)
        .accessibilityLabel("\(duration.minutes) minutes")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

#Preview("DurationChip — states") {
    HStack(spacing: Space.s3) {
        DurationChip(duration: .two, isSelected: false) {}
        DurationChip(duration: .five, isSelected: true) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
