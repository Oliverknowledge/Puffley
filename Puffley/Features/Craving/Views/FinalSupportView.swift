import SwiftUI

/// Craving flow, phase `.finalSupport` (craving-recommendation contract §7).
/// Reached only after two "Still craving" taps. Three choices, always the
/// user's — never auto-selected, and Puffley never picks a human over a model:
///
/// - ❤️ Ask a friend — the system Share Sheet, prefilled and non-punitive (§9).
/// - 🤖 Talk it through — one composed reflect/reframe line (§8).
/// - Just close — straight to the compassionate close.
///
/// Each leads to `.closed`; no choice loops back into a decision (M5).
struct FinalSupportView: View {
    @Bindable var state: CravingState

    @State private var appeared = false
    /// Presents the accountability Share Sheet (§9). On dismiss — whether the user
    /// shared or cancelled — the flow advances to the compassionate close.
    @State private var showShareSheet = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            FittingScrollView {
                VStack(spacing: Space.s7) {
                    Spacer(minLength: Space.s7)

                    VStack(spacing: Space.s3) {
                        Text("Still with you.")
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                            .multilineTextAlignment(.center)
                        Text("This is a hard one. What would help right now?")
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, Space.s5)

                    Spacer(minLength: Space.s4)

                    VStack(spacing: Space.s3) {
                        SecondaryButton("❤️  Ask a friend") {
                            PuffleyHaptic.selection.perform()
                            showShareSheet = true
                        }
                        SecondaryButton("🤖  Talk it through") {
                            PuffleyHaptic.selection.perform()
                            state.chooseTalkItThrough()
                        }
                        TertiaryButton("Just close") {
                            PuffleyHaptic.commit.perform()
                            state.chooseJustClose()
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
        .sheet(isPresented: $showShareSheet, onDismiss: { state.chooseAskAFriend() }) {
            CheckInShareSheet()
        }
    }
}

#Preview("Final support — 320pt") {
    FinalSupportView(state: .preview(.finalSupport))
        .frame(width: 320)
}

#Preview("Final support — 440pt") {
    FinalSupportView(state: .preview(.finalSupport))
        .frame(width: 440)
}

#Preview("Final support — XXL Dynamic Type") {
    FinalSupportView(state: .preview(.finalSupport))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
