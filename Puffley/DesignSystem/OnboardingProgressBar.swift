import SwiftUI

/// Onboarding progress indicator — **segmented**, one pill per substantive step,
/// with an animated fill as the user advances (`docs/ui-spec-v2.md` §5, §6).
///
/// `total` segments sit in a row; the first `step` are `primary`-filled, the
/// rest are `primaryTint` track. The fill advances on `Motion.progress` and
/// collapses to instant under Reduce Motion.
public struct OnboardingProgressBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let step: Int
    private let total: Int

    public init(step: Int, of total: Int) {
        self.step = step
        self.total = total
    }

    private var filled: Int { min(max(step, 0), total) }
    private var fraction: CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(filled) / CGFloat(total)
    }

    public var body: some View {
        HStack(spacing: Space.s1) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(index < filled ? Palette.primary : Palette.primaryTint)
                    .frame(height: 5)
            }
        }
        .animation(reduceMotion ? nil : Motion.progress, value: filled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(filled) of \(total)")
        .accessibilityValue("\(Int(fraction * 100))%")
    }
}

#Preview("OnboardingProgressBar — step 1 of 6") {
    OnboardingProgressBar(step: 1, of: 6)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("OnboardingProgressBar — step 4 of 6") {
    OnboardingProgressBar(step: 4, of: 6)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("OnboardingProgressBar — all steps") {
    VStack(spacing: Space.s4) {
        ForEach(1...6, id: \.self) { s in
            OnboardingProgressBar(step: s, of: 6)
        }
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("OnboardingProgressBar — accessibility5") {
    OnboardingProgressBar(step: 3, of: 6)
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility5)
}
