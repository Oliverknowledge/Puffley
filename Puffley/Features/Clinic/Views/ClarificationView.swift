import SwiftUI

/// The one or two questions the extraction genuinely could not answer.
///
/// **This screen earns its existence by usually not appearing.** A clear consultation
/// goes straight to review. When it does appear, the constraint is enforced upstream —
/// the server rejects more than two questions — because a model that can ask freely
/// will, and a clinician who is interrogated after every appointment stops recording
/// them.
///
/// Each question shows *why* it is being asked. A question whose reason is visible is
/// one a clinician can judge and dismiss; one without is an instruction from a machine.
/// Skipping is always available and never styled as a failure.
struct ClarificationView: View {
    let questions: [ClarificationQuestion]
    /// Owns the microphone and the Scribe call, so an answer can be spoken rather than
    /// typed — the same pipeline the consultation itself used. Optional so previews and
    /// the existing tests can render the typed-only screen unchanged.
    var state: ClinicSessionState?
    var onAnswer: ([ClarificationAnswer]) -> Void
    var onSkip: () -> Void

    @State private var responses: [String: String] = [:]
    @State private var appeared = false
    @FocusState private var focused: String?

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            // Always scrolls — see the note in ConsentView: `FittingScrollView`
            // renders directly below accessibility sizes, which collapses the leading
            // spacer and pushes the title under the status bar.
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    if let state, !state.isTypingInstead {
                        ConversationTurnView(state: state)
                            .pageEntrance(appeared)
                    } else {
                        header
                        ForEach(Array(questions.enumerated()), id: \.element.id) { index, question in
                            card(question)
                                .pageEntrance(appeared)
                                .animation(Motion.pageEntrance.delay(Double(min(index, 6)) * Motion.staggerStep),
                                           value: appeared)
                        }
                        actions
                    }
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s7)
            }
        }
        .onAppear { appeared = true }
        .task {
            // Idempotent in the state: a re-render must not make Puffley ask twice.
            await state?.beginConversation()
        }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(questions.count == 1 ? Copy.titleOne : Copy.titleTwo)
                .font(Typo.title1)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(Copy.subtitle)
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .pageEntrance(appeared)
    }

    @ViewBuilder private func card(_ question: ClarificationQuestion) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(alignment: .top, spacing: Space.s3) {
                    // A Claude reading, at Claude weight — this is Puffley noticing a
                    // gap, not a fact about the consultation.
                    ProvenanceGlyph(.claudeReading)
                    Text(question.question)
                        .font(Typo.bodyEmphasis)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(question.why)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, IconSize.leadingSymbol + Space.s3)
            }

            if question.options.isEmpty {
                freeText(question)
            } else {
                options(question)
            }
        }
        .padding(Space.s5)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(Palette.hairline, lineWidth: 1))
    }

    @ViewBuilder private func options(_ question: ClarificationQuestion) -> some View {
        VStack(spacing: Space.s2) {
            ForEach(question.options, id: \.self) { option in
                SelectableCard(title: option,
                               isSelected: responses[question.id] == option) {
                    // Re-tapping clears, so a tapped-by-accident answer is one tap to
                    // undo rather than something to be talked out of.
                    responses[question.id] = responses[question.id] == option ? nil : option
                }
            }
            // Every option list also accepts typing: a fixed list that does not
            // contain the real answer is worse than no list.
            freeText(question, label: Copy.somethingElse)
        }
    }

    @ViewBuilder private func freeText(_ question: ClarificationQuestion, label: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let label {
                Text(label)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            TextField(Copy.answerPrompt, text: binding(for: question.id), axis: .vertical)
                .lineLimit(1...3)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .focused($focused, equals: question.id)
                .padding(Space.s4)
                .background(Palette.surfaceSunken,
                            in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(focused == question.id ? Palette.primary : .clear, lineWidth: 1))
                .animation(Motion.control, value: focused)
                .accessibilityLabel(question.question)

            if state != nil { dictation(question) }
        }
    }

    /// Speak the answer instead of typing it.
    ///
    /// **The text lands in the field, not in the answer.** Scribe's output is a draft
    /// of what the clinician meant; they read it back and can edit it before it becomes
    /// an instruction Puffley follows. Anything else would let a mishearing become a
    /// clinical delegation without a human ever seeing it.
    @ViewBuilder private func dictation(_ question: ClarificationQuestion) -> some View {
        if let state {
            let isRecording = state.dictatingQuestionID == question.id
            let isTranscribing = state.transcribingAnswerID == question.id
            // One microphone: while one question is recording or transcribing, the
            // others' controls are inert rather than hidden, so the row does not reflow
            // underneath a finger.
            let busyElsewhere = (state.dictatingQuestionID != nil && !isRecording)
                || (state.transcribingAnswerID != nil && !isTranscribing)

            HStack(spacing: Space.s3) {
                Button {
                    PuffleyHaptic.selection.perform()
                    focused = nil
                    Task {
                        if isRecording {
                            if let spoken = await state.finishDictating() {
                                // Appended, so dictating twice adds to the answer
                                // rather than silently discarding the first attempt.
                                let existing = responses[question.id]?.trimmed ?? ""
                                responses[question.id] = existing.isEmpty ? spoken : "\(existing) \(spoken)"
                            }
                        } else {
                            await state.beginDictating(questionID: question.id)
                        }
                    }
                } label: {
                    HStack(spacing: Space.s2) {
                        Image(systemName: isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(Typo.footnote.weight(.semibold))
                        Text(isRecording ? Copy.stopDictating : Copy.startDictating)
                            .font(Typo.footnote.weight(.semibold))
                    }
                    .foregroundStyle(isRecording ? Palette.outcomeOver : Palette.primary)
                }
                .disabled(isTranscribing || busyElsewhere)
                .opacity(busyElsewhere ? 0.4 : 1)
                .accessibilityLabel(isRecording ? Copy.stopDictating : Copy.startDictating)
                .accessibilityHint(question.question)

                if isTranscribing {
                    SwiftUI.ProgressView()
                        .controlSize(.small)
                        .tint(Palette.primary)
                    Text(Copy.transcribing)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.inkTertiary)
                }
                Spacer(minLength: 0)
            }
            .animation(Motion.control, value: state.dictatingQuestionID)
            .animation(Motion.control, value: state.transcribingAnswerID)

            // Never a dead end: the typed field above stays available, so this reports
            // what happened rather than blocking.
            if let error = state.dictationError, isRecording || isTranscribing || !hasAnyDictationElsewhere {
                Text(error)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.outcomeOver)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Whether some other question owns the microphone right now — used so a dictation
    /// error is shown once, under the question it belongs to.
    private var hasAnyDictationElsewhere: Bool {
        guard let state else { return false }
        return state.dictatingQuestionID != nil || state.transcribingAnswerID != nil
    }

    /// One binding for both the option taps and the text field, so typing after
    /// tapping replaces the tapped answer rather than fighting it.
    private func binding(for id: String) -> Binding<String> {
        Binding(get: { responses[id] ?? "" },
                set: { responses[id] = $0.isEmpty ? nil : $0 })
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: Space.s3) {
            PrimaryButton(Copy.continueTitle, isEnabled: hasAnyAnswer) {
                PuffleyHaptic.commit.perform()
                focused = nil
                onAnswer(questions.compactMap { question in
                    guard let answer = responses[question.id]?.trimmed, !answer.isEmpty else { return nil }
                    return ClarificationAnswer(questionId: question.id, answer: answer)
                })
            }
            TertiaryButton(Copy.skip) {
                PuffleyHaptic.selection.perform()
                focused = nil
                onSkip()
            }
        }
    }

    /// One answer is enough to continue. Requiring both would make the second question
    /// a gate rather than a question, and the review screen can express anything
    /// either of them could.
    private var hasAnyAnswer: Bool {
        questions.contains { !(responses[$0.id]?.trimmed ?? "").isEmpty }
    }

    enum Copy {
        static let titleOne = "One thing I couldn't work out"
        static let titleTwo = "Two things I couldn't work out"
        static let subtitle = "Everything else was clear. Answer these and I'll finish the draft — or skip and fill them in yourself on the next screen."
        static let answerPrompt = "Type an answer"
        static let somethingElse = "Or say it in your own words"
        static let startDictating = "Say it instead"
        static let stopDictating = "Stop and use this"
        static let transcribing = "Writing that down…"
        static let continueTitle = "Continue"
        static let skip = "Skip — I'll do it on the review screen"
    }
}


#if DEBUG
#Preview("Clarification") {
    ClarificationView(questions: ClinicPreviewFixture.clarificationQuestions,
                      onAnswer: { _ in }, onSkip: {})
}
#endif
