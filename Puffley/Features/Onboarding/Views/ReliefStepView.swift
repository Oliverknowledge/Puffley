import SwiftUI

/// S4 · Relief. The hopeful pivot: an unmanageable total collapses to one
/// winnable act. The year figure matches the Horizon's; "Just the next one."
/// carries the accent weight. One-way: no back.
struct ReliefStepView: View {
    @Bindable var state: OnboardingState

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(alignment: .leading, spacing: Space.s5) {
                Spacer(minLength: Space.s7)

                Text("You don't have to change \(state.annualPuffs.formatted()).")
                    .font(Typo.displayXL)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Just the next one.")
                    .font(Typo.displayXL)
                    .foregroundStyle(Palette.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You don't have to change \(state.annualPuffs.formatted()). Just the next one.")
        } cta: {
            BottomCTABar(primaryTitle: "Continue") {
                PuffleyHaptic.commit.perform()
                state.advance()
            }
        }
    }
}

#Preview("Relief — 5/day") {
    ReliefStepView(state: .preview(step: .relief, baseline: "5")).frame(width: 320)
}

#Preview("Relief — 60/day") {
    ReliefStepView(state: .preview(step: .relief, baseline: "60")).frame(width: 320)
}
