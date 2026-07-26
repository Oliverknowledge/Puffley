import SwiftUI

/// The other half of the medication boundary: the questions Puffley wouldn't
/// answer, kept so they can be asked of someone who can.
///
/// Standalone-first — there is no clinician account, no "send to your GP", no
/// empty slot where a clinician would go. It is a list the person owns: read it
/// out at an appointment, or delete anything they no longer need.
struct SavedQuestionsView: View {
    let store: ClinicalQuestionStore
    var onDone: () -> Void = {}

    @State private var questions: [ClinicalQuestion] = []
    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            FittingScrollView {
                VStack(spacing: Space.s6) {
                    Spacer(minLength: Space.s7)

                    VStack(spacing: Space.s3) {
                        Text(MedicationBoundary.Copy.listTitle)
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                            .multilineTextAlignment(.center)
                        Text(MedicationBoundary.Copy.listIntro)
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, Space.s5)

                    VStack(spacing: Space.s3) {
                        if questions.isEmpty {
                            Text(MedicationBoundary.Copy.listEmpty)
                                .font(Typo.subhead)
                                .foregroundStyle(Palette.inkTertiary)
                                .multilineTextAlignment(.center)
                        } else {
                            ForEach(questions) { question in
                                row(question)
                            }
                        }
                    }
                    .padding(.horizontal, Space.s5)

                    Spacer(minLength: Space.s4)

                    TertiaryButton("Done") {
                        PuffleyHaptic.selection.perform()
                        onDone()
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear {
            appeared = true
            reload()
        }
    }

    @ViewBuilder private func row(_ question: ClinicalQuestion) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(question.text)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .multilineTextAlignment(.leading)
                Text(question.askedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                PuffleyHaptic.selection.perform()
                delete(question)
            } label: {
                Image(systemName: "xmark")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(width: 44, height: 44)   // full tap target, quiet mark
            }
            .accessibilityLabel("Delete question")
        }
        .padding(Space.s4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func reload() { questions = (try? store.all()) ?? [] }

    private func delete(_ question: ClinicalQuestion) {
        try? store.delete(id: question.id)
        reload()
    }
}

#Preview("Saved questions — 320pt") {
    SavedQuestionsView(store: InMemoryClinicalQuestionStore([
        ClinicalQuestion(text: "Can I use a patch and the gum on the same day?",
                         askedAt: Date().addingTimeInterval(-3_600)),
        ClinicalQuestion(text: "Should I drop to a lower strength patch this week?",
                         askedAt: Date().addingTimeInterval(-172_800)),
    ]))
    .frame(width: 320)
}

#Preview("Saved questions — empty") {
    SavedQuestionsView(store: InMemoryClinicalQuestionStore())
        .frame(width: 320)
}
