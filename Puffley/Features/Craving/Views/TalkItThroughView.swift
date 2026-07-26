import SwiftUI

/// Craving flow, phase `.talkItThrough` (craving-recommendation contract §8, M2).
/// Shows EXACTLY ONE composed reflect/reframe line — no text input, no follow-up
/// turn — then a single Close back to the compassionate close.
///
/// The line comes from the injected `ClaudeMomentClient`; offline or on any
/// failure `CravingState` falls back to the deterministic fixture line (M1), so
/// this screen always has something calm and true to show. While the line loads,
/// a quiet spinner stands in.
struct TalkItThroughView: View {
    @Bindable var state: CravingState

    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            FittingScrollView {
                VStack(spacing: Space.s7) {
                    Spacer(minLength: Space.s7)

                    Group {
                        if let line = state.talkItThroughLine {
                            Text(line)
                                .font(Typo.title2)
                                .foregroundStyle(Palette.inkPrimary)
                                .multilineTextAlignment(.center)
                        } else {
                            // Qualified: the app's own `ProgressView` shadows the
                            // SwiftUI spinner in this module.
                            SwiftUI.ProgressView()
                                .tint(Palette.accent)
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .frame(maxWidth: .infinity)

                    Spacer(minLength: Space.s4)

                    PrimaryButton("Close") {
                        PuffleyHaptic.commit.perform()
                        state.closeTalkItThrough()
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                    .disabled(state.isTalkItThroughLoading)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }
}

#Preview("Talk it through — 320pt") {
    TalkItThroughView(state: .preview(.talkItThrough))
        .frame(width: 320)
}

#Preview("Talk it through — 440pt") {
    TalkItThroughView(state: .preview(.talkItThrough))
        .frame(width: 440)
}

#Preview("Talk it through — XXL Dynamic Type") {
    TalkItThroughView(state: .preview(.talkItThrough))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
