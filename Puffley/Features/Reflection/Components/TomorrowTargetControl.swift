import SwiftUI

/// "Tomorrow's limit" — a stepper-and-field row bound to
/// `ReflectionState.tomorrowTarget`. Prefilled from the curve
/// (`reflectionPrefill`), user-adjustable, never below `minimum`.
///
/// `ReflectionState.submit()` clamps the persisted value to `plan.floorTarget`,
/// but `floorTarget` itself isn't part of the frozen public surface exposed
/// to the UI layer — so this control enforces the one bound it can see
/// directly (never offer a value below 1) and trusts the state to do the
/// rest, per `docs/phase-4-api-contract.md`: "the state clamps, but the
/// control should not offer sub-1 values."
///
/// `suggested` is the curve's original prefill, captured once by the caller
/// before the user (or a re-anchor) can move `value` — this is what powers
/// the "Suggested: N" line even after the field has been adjusted.
struct TomorrowTargetControl: View {
    @Binding var value: Int
    let suggested: Int

    private let minimum = 1

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("Tomorrow's limit")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)

                HStack(spacing: Space.s4) {
                    stepperButton(systemName: "minus", label: "Decrease tomorrow's limit") {
                        guard value > minimum else { return }
                        PuffleyHaptic.selection.perform()
                        value = max(minimum, value - 1)
                    }
                    .disabled(value <= minimum)

                    Text("\(value)")
                        .font(Typo.title1)
                        .foregroundStyle(Palette.inkPrimary)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Tomorrow's limit, \(value) puffs")

                    stepperButton(systemName: "plus", label: "Increase tomorrow's limit") {
                        PuffleyHaptic.selection.perform()
                        value += 1
                    }
                }

                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("Suggested: \(suggested) puffs")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                    Text("Changes tomorrow only. Your plan stays the same.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
        }
    }

    private func stepperButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(Typo.headline)
                .foregroundStyle(Palette.primary)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .fill(Palette.surfaceSunken)
                )
        }
        .pressable()
        .accessibilityLabel(label)
    }
}

#Preview("TomorrowTargetControl — at suggestion") {
    TomorrowTargetControl(value: .constant(10), suggested: 10)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("TomorrowTargetControl — adjusted") {
    TomorrowTargetControl(value: .constant(6), suggested: 10)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("TomorrowTargetControl — at minimum") {
    TomorrowTargetControl(value: .constant(1), suggested: 3)
        .padding(Space.s5)
        .background(Palette.canvas)
}
