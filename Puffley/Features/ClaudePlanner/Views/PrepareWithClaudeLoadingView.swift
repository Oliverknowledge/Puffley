import SwiftUI

/// The calm loading state while a plan is being built (claude-planner-api-contract
/// §9). Deliberately free of medical, prediction, or diagnosis wording — it only
/// says Puffley is reading the patterns the user already logged.
///
/// Reduce Motion aware: the spinner is the system `ProgressView`, which respects
/// the setting; no bespoke looping animation is added.
public struct PrepareWithClaudeLoadingView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: Space.s5) {
            Spacer(minLength: Space.s7)

            SwiftUI.ProgressView()
                .progressViewStyle(.circular)
                .tint(Palette.primary)
                .scaleEffect(1.3)
                .accessibilityHidden(true)

            VStack(spacing: Space.s2) {
                Text("Building a plan from your logged patterns…")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Reading the moments you recorded — nothing new is being collected.")
                    .font(Typo.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: Space.s7)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.s5)
        .background(Palette.canvas)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Building a plan from your logged patterns")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

#if DEBUG
#Preview("Loading") {
    PrepareWithClaudeLoadingView()
}

#Preview("Loading — XXL") {
    PrepareWithClaudeLoadingView()
        .dynamicTypeSize(.accessibility3)
}
#endif
