import SwiftUI

/// The optional "What's making this harder?" input (craving-understanding contract
/// §3, U2). Apple-Journal, not a chat: one field, one question, submit or skip.
/// Presented as a sheet from the recommendation screen. Raw words are never
/// persisted (U6). Text only — voice dictation was removed after it proved to crash
/// on-device inside AVAudioEngine; typing is the reliable path.
struct UnderstandingInputView: View {
    @Bindable var state: CravingState
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @FocusState private var focused: Bool

    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("What's making this harder?")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)

                TextField("A few words…", text: $text, axis: .vertical)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .lineLimit(3...6)
                    .focused($focused)
                    .padding(Space.s4)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityLabel("What's making this harder")

                Text("Optional. Puffley uses this to understand this moment — your words aren't saved.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)

                Spacer(minLength: Space.s4)

                VStack(spacing: Space.s3) {
                    PrimaryButton("Continue") {
                        PuffleyHaptic.commit.perform()
                        state.submitUnderstanding(text)
                        dismiss()
                    }
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.5)

                    TertiaryButton("Skip") {
                        PuffleyHaptic.selection.perform()
                        dismiss()
                    }
                }
            }
            .padding(Space.s5)
        }
        .onAppear { focused = true }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

#Preview("Understanding input") {
    Color.clear.sheet(isPresented: .constant(true)) {
        UnderstandingInputView(state: .preview(.recommendation))
    }
}
