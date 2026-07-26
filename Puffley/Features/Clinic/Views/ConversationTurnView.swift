import SwiftUI

/// The clarification as a short spoken exchange rather than a form.
///
/// **One question on screen, one thing to do.** Puffley asks aloud, the clinician
/// answers aloud, Puffley echoes back what it heard and moves on. The consultation was
/// hands-free; the two questions that follow it should not be the moment a keyboard
/// appears, with the patient still in the room.
///
/// **The written question is always visible.** The voice is an enhancement, not the
/// channel — if speech fails, is muted, or is simply missed, the question is right
/// there to read and the same button answers it. Nothing here depends on audio having
/// worked.
///
/// **Nothing advances on a timer.** A consulting room has pauses in it. Listening ends
/// when the clinician says it does.
struct ConversationTurnView: View {
    @Bindable var state: ClinicSessionState

    private var question: ClarificationQuestion? { state.currentQuestion }
    private var questionNumber: Int { state.conversationIndex + 1 }
    private var questionCount: Int { state.conversationQuestions.count }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s6) {
            progress
            if let question { prompt(question) }
            heard
            controls
            fallback
        }
        .animation(Motion.control, value: state.turn)
        .animation(Motion.control, value: state.heardAnswer)
    }

    // MARK: - Where we are

    /// "Question 1 of 2". Two questions is the cap, and knowing it is nearly over is
    /// what makes a spoken exchange feel bounded rather than open-ended.
    @ViewBuilder private var progress: some View {
        if questionCount > 1 {
            Text(Copy.progress(questionNumber, of: questionCount))
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .textCase(.uppercase)
                .kerning(0.6)
        }
    }

    // MARK: - What Puffley is asking

    @ViewBuilder private func prompt(_ question: ClarificationQuestion) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top, spacing: Space.s3) {
                // A Claude reading, at Claude weight — Puffley noticing a gap, never a
                // fact about the consultation.
                ProvenanceGlyph(.claudeReading)
                Text(question.question)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(question.why)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, IconSize.leadingSymbol + Space.s3)
        }
        .accessibilityElement(children: .combine)
    }

    /// What Puffley understood, shown as soon as it has heard it. On screen before it
    /// is used, so a mishearing is visible rather than discovered later in the plan.
    @ViewBuilder private var heard: some View {
        if let answer = state.heardAnswer {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(Copy.heardLabel)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                Text("“\(answer)”")
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.s5)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Copy.heardAccessibility(answer))
        }
    }

    // MARK: - The one live control

    @ViewBuilder private var controls: some View {
        VStack(spacing: Space.s3) {
            switch state.turn {
            case .asking:
                status(Copy.asking, isBusy: true)
                // Answerable before Puffley has finished speaking: talking over it is
                // how people actually behave, and waiting would be the app's problem
                // rather than the clinician's.
                PrimaryButton(Copy.answer) { Task { await state.startAnswering() } }

            case .listening(let isRecording):
                if isRecording {
                    status(Copy.listening, isBusy: false)
                    PrimaryButton(Copy.doneSpeaking) { Task { await state.finishAnswering() } }
                } else {
                    PrimaryButton(Copy.answer) { Task { await state.startAnswering() } }
                }

            case .hearing:
                status(Copy.hearing, isBusy: true)

            case .confirming(let line):
                status(line, isBusy: false)

            case .done:
                status(Copy.finishing, isBusy: true)
            }

            if state.turn.allowsSkip {
                TertiaryButton(Copy.skipOne) { Task { await state.skipCurrentQuestion() } }
            }

            if let error = state.dictationError {
                Text(error)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.outcomeOver)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A line of state with an optional spinner. Deliberately plain: a consulting room
    /// does not need an animated assistant, it needs to know whether it is being heard.
    @ViewBuilder private func status(_ text: String, isBusy: Bool) -> some View {
        HStack(spacing: Space.s2) {
            if isBusy {
                SwiftUI.ProgressView().controlSize(.small).tint(Palette.primary)
            } else {
                Circle()
                    .fill(Palette.primary)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - The written way out

    /// Accessibility, a failed transcription, or simply preferring to type. Always
    /// available, never styled as a failure.
    @ViewBuilder private var fallback: some View {
        TertiaryButton(Copy.typeInstead) { Task { await state.typeInstead() } }
    }

    enum Copy {
        static func progress(_ n: Int, of total: Int) -> String { "Question \(n) of \(total)" }
        static let asking = "Puffley is asking…"
        static let listening = "Listening — take your time."
        static let hearing = "Writing that down…"
        static let finishing = "Updating the plan…"
        static let heardLabel = "Puffley heard"
        static let answer = "Answer out loud"
        static let doneSpeaking = "That's my answer"
        static let skipOne = "Skip this one"
        static let typeInstead = "Edit manually instead"

        static func heardAccessibility(_ answer: String) -> String {
            "Puffley heard: \(answer)"
        }
    }
}

private extension ClinicSessionState.ConversationTurn {
    /// Skipping is offered whenever the clinician holds the turn. Not while Puffley is
    /// transcribing or finishing, where the button would race the work already running.
    var allowsSkip: Bool {
        switch self {
        case .asking, .listening: return true
        case .hearing, .confirming, .done: return false
        }
    }
}

#if DEBUG
#Preview("Conversation — asking") {
    let state = ClinicSessionState(clinicianName: "Dr Chen")
    state.seed(.clarifying(ClinicPreviewFixture.clarificationQuestions), draft: nil)
    return ScrollView { ConversationTurnView(state: state).padding(Space.s5) }
        .background(Palette.canvas)
}
#endif
