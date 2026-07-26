import SwiftUI

/// S0 · Arrive — the first impression. Rather than a small mascot over flat
/// canvas, the mascot rests in a soft "sun behind the cloud" halo on the dawn
/// sky (`OnboardingScaffold`'s atmosphere) and drifts gently, with the serif
/// headline and one warm line centred beneath it. Still uses the scaffold so the
/// CTA keeps its reserved, scroll-safe slot on SE and at accessibility sizes
/// (`OnboardingCTAVisibilityTests`).
struct ArriveStepView: View {
    @Bindable var state: OnboardingState

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(spacing: Space.s7) {
                // Sit the hero a little below the top so it reads centred on tall
                // screens; a fixed spacer (not a flexible one) stays scroll-safe at XXL.
                Spacer(minLength: Space.s8)

                WelcomeHero()

                VStack(spacing: Space.s3) {
                    Text("A calmer way to vape less.")
                        .font(Typo.displayXL)
                        .foregroundStyle(Palette.inkPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Gradual, private, and at a pace you choose.")
                        .font(Typo.bodyEmphasis)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)

                Spacer(minLength: Space.s6)
            }
            .frame(maxWidth: .infinity)
        } cta: {
            BottomCTABar(primaryTitle: "Begin") {
                PuffleyHaptic.commit.perform()
                state.advance()
            }
        }
    }
}

/// The mascot resting in a soft warm halo (the "sun behind the cloud"), drifting
/// on a slow, calming bob. Reduce Motion → perfectly still. Decorative; the
/// mascot already hides itself from assistive tech.
private struct WelcomeHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var floating = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Palette.accent.opacity(0.10))
                .frame(width: 260, height: 260)
                .blur(radius: 2)
            Circle()
                .fill(Palette.accent.opacity(0.14))
                .frame(width: 180, height: 180)
            PuffleyMascot(.settled, size: 168)
        }
        .frame(maxWidth: .infinity)
        .offset(y: floating ? -6 : 6)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) {
                floating = true
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Arrive — 320pt") {
    ArriveStepView(state: .preview(step: .arrive)).frame(width: 320)
}

#Preview("Arrive — 440pt") {
    ArriveStepView(state: .preview(step: .arrive)).frame(width: 440)
}

#Preview("Arrive — accessibility XXL") {
    ArriveStepView(state: .preview(step: .arrive))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .accessibility3)
}
