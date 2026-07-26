import SwiftUI

/// S1 · Intent. One gentle, single-select question that personalises tone and
/// creates a small self-authored commitment — without assuming abstinence. The
/// selection is ephemeral (`state.selectedIntent`); Continue is always allowed
/// (skippable with no wrong answer).
struct IntentStepView: View {
    @Bindable var state: OnboardingState

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(alignment: .leading, spacing: Space.s6) {
                OnboardingHeading("What would feel like a win?")

                VStack(spacing: Space.s3) {
                    ForEach(WinIntent.allCases) { intent in
                        choice(intent)
                    }
                }
            }
        } cta: {
            BottomCTABar(primaryTitle: "Continue") {
                PuffleyHaptic.commit.perform()
                state.advance()
            }
        }
    }

    private func choice(_ intent: WinIntent) -> some View {
        let selected = state.selectedIntent == intent
        return Button {
            PuffleyHaptic.selection.perform()
            state.selectedIntent = selected ? nil : intent
        } label: {
            HStack(spacing: Space.s3) {
                Text(intent.title)
                    .font(Typo.headline)
                    .foregroundStyle(selected ? Palette.primary : Palette.inkPrimary)
                Spacer(minLength: Space.s2)
                if selected {
                    Image(systemName: "checkmark")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.primary)
                }
            }
            .padding(Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(selected ? Palette.primaryTint : Palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(selected ? Palette.primary : Palette.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressable()
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

#Preview("Intent — none selected") {
    IntentStepView(state: .preview(step: .intent)).frame(width: 320)
}

#Preview("Intent — selected") {
    IntentStepView(state: .preview(step: .intent, intent: .cutDown)).frame(width: 320)
}
