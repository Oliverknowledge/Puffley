import SwiftUI

/// The explicit, consented preparation offer (recovery-engine contract §0, §5).
/// Asks whether to schedule a *reminder* for the next occurrence of the risk
/// window — one that, when tapped, opens the app pre-filled to start the delay on
/// one deliberate tap. Nothing here starts a delay or promises any automation.
///
/// Offers the four contract choices: accept, change the duration (reusing the
/// craving flow's `DelayDuration` chips), decline, turn future offers off, or
/// switch to Minimal. Declining changes nothing (contract §5). The prompt
/// sentence comes from `RecoveryCopy` — this view writes no behavioural claim.
public struct PreparationOfferView: View {
    @Bindable private var state: RecoveryState

    private let columns = [
        GridItem(.flexible(), spacing: Space.s3),
        GridItem(.flexible(), spacing: Space.s3),
    ]

    public init(state: RecoveryState) {
        self.state = state
    }

    private var prompt: String {
        RecoveryCopy.offerPrompt(minutes: state.selectedDuration.minutes, mode: state.mode)
    }

    public var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                Label {
                    Text("Prepare for this window")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                } icon: {
                    Image(systemName: "bell.badge")
                        .foregroundStyle(Palette.accent)
                }

                if !prompt.isEmpty {
                    Text(prompt)
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("A reminder pre-fills your delay so you can start it with one tap. It never starts on its own.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                durationPicker

                VStack(spacing: Space.s2) {
                    PrimaryButton("Set a reminder") {
                        PuffleyHaptic.commit.perform()
                        state.accept()
                    }
                    TertiaryButton("Not now") { state.decline() }
                }

                HStack(spacing: Space.s4) {
                    Button("Turn off suggestions") { state.disableOffers() }
                    Spacer(minLength: Space.s2)
                    Button("Use minimal mode") { state.setMode(.minimal) }
                }
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var durationPicker: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Delay length")
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
            LazyVGrid(columns: columns, spacing: Space.s3) {
                ForEach(DelayDuration.allCases, id: \.self) { duration in
                    DurationChip(duration: duration,
                                 isSelected: state.selectedDuration == duration) {
                        state.selectedDuration = duration
                    }
                }
            }
        }
    }
}

#if DEBUG
#Preview("Offer — visible") {
    ScrollView {
        PreparationOfferView(state: .preview(.offerVisible))
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("Offer — XXL Dynamic Type") {
    ScrollView {
        PreparationOfferView(state: .preview(.offerVisible))
            .padding(Space.s5)
    }
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility2)
}
#endif
