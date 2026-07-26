import SwiftUI

/// Craving flow, phase `.outcome` (craving-recommendation contract §5, C4).
/// "How are you now?" with **three equal-weight** choices: It passed / Still
/// craving / I vaped.
///
/// The single most important rule in this flow: identical visual weight, no
/// red/orange, no glyph, no mascot, no shame. All three use the SAME button
/// treatment (`SecondaryButton`) and the SAME commit haptic, so nothing — not
/// even to assistive tech — marks "I vaped" as failure or "It passed" as the
/// main action. "Still craving" is not an outcome: it advances the flow (§5).
struct OutcomeView: View {
    @Bindable var state: CravingState

    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            FittingScrollView {
                VStack(spacing: Space.s7) {
                    Spacer(minLength: Space.s7)

                    Text("How are you now?")
                        .font(Typo.title1)
                        .foregroundStyle(Palette.inkPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Space.s5)

                    Spacer(minLength: Space.s4)

                    // Three identical-weight buttons, identical commit haptic.
                    VStack(spacing: Space.s3) {
                        SecondaryButton("It passed") {
                            PuffleyHaptic.commit.perform()
                            state.recordPassed()
                        }
                        SecondaryButton("Still craving") {
                            PuffleyHaptic.commit.perform()
                            state.stillCraving()
                        }
                        SecondaryButton("I vaped") {
                            PuffleyHaptic.commit.perform()
                            state.recordVaped()
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }
}

#Preview("Outcome — 320pt") {
    OutcomeView(state: .preview(.outcome))
        .frame(width: 320)
}

#Preview("Outcome — 440pt") {
    OutcomeView(state: .preview(.outcome))
        .frame(width: 440)
}

#Preview("Outcome — XXL Dynamic Type") {
    OutcomeView(state: .preview(.outcome))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
