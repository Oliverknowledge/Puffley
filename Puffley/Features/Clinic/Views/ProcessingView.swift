import SwiftUI

/// Waiting, while the transcript and then the draft are made.
///
/// **It says what is happening, not that something is.** A spinner over "Please wait"
/// is indistinguishable from a hang, and this wait is long enough — tens of seconds
/// for a real consultation — that a clinician standing next to a patient needs to know
/// it is progressing. The two stages are named, and the one in progress is the only
/// one at full weight.
struct ProcessingView: View {
    let stage: Stage
    var onCancel: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    enum Stage: Equatable {
        case transcribing
        case extracting
        /// A second extraction pass, after the clinician answered a question.
        case reExtracting

        var index: Int {
            switch self {
            case .transcribing: return 0
            case .extracting, .reExtracting: return 1
            }
        }

        var title: String {
            switch self {
            case .transcribing:  return "Writing down what was said"
            case .extracting:    return "Reading the plan out of it"
            case .reExtracting:  return "Updating the plan with your answer"
            }
        }
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            VStack(spacing: Space.s7) {
                Spacer()
                mascot
                VStack(spacing: Space.s5) {
                    Text(stage.title)
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkPrimary)
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                    steps
                }
                Text(Copy.reassurance)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if let onCancel {
                    TertiaryButton(Copy.cancel) {
                        PuffleyHaptic.selection.perform()
                        onCancel()
                    }
                }
            }
            .padding(.horizontal, Space.s5)
            .padding(.bottom, Space.s6)
            .pageEntrance(appeared)
        }
        .onAppear { appeared = true }
        .accessibilityElement(children: .contain)
        // A live region, so VoiceOver announces the move from one stage to the next
        // rather than leaving the user on a silent screen.
        .accessibilityLabel(stage.title)
    }

    @ViewBuilder private var mascot: some View {
        PuffleyMascot(.attentive, size: 96)
            .scaleEffect(appeared && !reduceMotion ? 1 : 0.96)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.6).repeatForever(autoreverses: true),
                       value: appeared)
    }

    @ViewBuilder private var steps: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            step(0, Copy.stepTranscribe)
            step(1, Copy.stepExtract)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityHidden(true)
    }

    @ViewBuilder private func step(_ index: Int, _ title: String) -> some View {
        let isDone = stage.index > index
        let isActive = stage.index == index
        HStack(spacing: Space.s3) {
            Group {
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.primary)
                } else if isActive {
                    // Fully qualified: the app has its own `ProgressView` (the Learn
                    // tab), which shadows SwiftUI's inside this module.
                    SwiftUI.ProgressView().controlSize(.small).tint(Palette.primary)
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(Palette.inkTertiary.opacity(0.5))
                }
            }
            .font(.system(size: IconSize.leadingSymbol))
            .frame(width: IconSize.leadingSymbol)

            Text(title)
                .font(isActive ? Typo.bodyEmphasis : Typo.body)
                .foregroundStyle(isDone || isActive ? Palette.inkPrimary : Palette.inkTertiary)
        }
        .animation(Motion.control, value: stage)
    }

    enum Copy {
        static let stepTranscribe = "Transcribing the consultation"
        static let stepExtract = "Drafting the plan"
        static let reassurance = "The recording is deleted as soon as it's transcribed. Nothing is saved until you approve it."
        static let cancel = "Cancel"
    }
}

#if DEBUG
#Preview("Transcribing") { ProcessingView(stage: .transcribing) }
#Preview("Extracting") { ProcessingView(stage: .extracting) }
#endif
