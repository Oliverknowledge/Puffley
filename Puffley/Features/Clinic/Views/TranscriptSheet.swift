import SwiftUI

/// The full transcript, for when a clinician wants to check the whole thing rather
/// than one citation.
///
/// **Available, never imposed.** The review screen shows evidence per item because
/// that is what a reviewer actually needs; this exists for the case where someone
/// wants to see everything that was said — which is a reasonable thing to want when
/// the alternative is trusting a summary.
///
/// The transcript is shown exactly as transcribed, misrecognitions included. Tidying
/// it would make the quotes on the review screen stop matching what is here, and the
/// match is the point.
struct TranscriptSheet: View {
    let transcript: ConsultationTranscript
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s5) {
                    Text(Copy.note)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, Space.s2)

                    ForEach(transcript.turns) { turn in
                        turnRow(turn)
                    }
                }
                .padding(.horizontal, Space.s5)
                .padding(.vertical, Space.s5)
            }
            .background(Palette.canvas)
            .navigationTitle(Copy.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Copy.done) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func turnRow(_ turn: ConsultationTranscript.Turn) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(turn.speaker.label)
                    .font(Typo.caption.weight(.semibold))
                    // The clinician's turns carry the accent so the two voices are
                    // separable at a glance without either being louder.
                    .foregroundStyle(turn.speaker == .clinician ? Palette.primary : Palette.inkSecondary)
                Text(turn.timecode)
                    .font(Typo.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.inkTertiary)
            }
            Text(turn.text)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    enum Copy {
        static let title = "Transcript"
        static let done = "Done"
        static let note = "As transcribed, including any mishearings. This is what Puffley quoted from — it isn't tidied up, so you can check every quote against it."
    }
}

#if DEBUG
#Preview("Transcript") {
    TranscriptSheet(transcript: ClinicPreviewFixture.transcript)
}
#endif
