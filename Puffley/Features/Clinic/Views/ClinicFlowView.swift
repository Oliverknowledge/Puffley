import SwiftUI

/// The consultation flow, start to finish.
///
/// One view owns the phase-to-screen mapping so the order of the steps is legible in
/// a single `switch` rather than distributed across seven screens that each know what
/// comes next. The individual screens take closures and know nothing about the flow —
/// which is what lets them be previewed and tested on their own.
struct ClinicFlowView: View {
    @Bindable var state: ClinicSessionState
    var onExit: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch state.phase {
            case .consent:
                ConsentView(state: state, onCancel: onExit)
                    .transition(transition)

            case .recording:
                RecordingView(state: state, onCancel: onExit)
                    .transition(transition)

            case .transcribing:
                ProcessingView(stage: .transcribing, onCancel: { state.cancel() })
                    .transition(transition)

            case .extracting:
                ProcessingView(stage: .extracting, onCancel: { state.cancel() })
                    .transition(transition)

            case .reExtracting:
                ProcessingView(stage: .reExtracting)
                    .transition(transition)

            case .clarifying(let questions, _):
                ClarificationView(questions: questions,
                                  state: state,
                                  onAnswer: { state.answer($0) },
                                  onSkip: { state.skipClarification() })
                    .transition(transition)

            case .review:
                DraftReviewView(state: state, onCancel: onExit)
                    .transition(transition)

            case .patientVerification:
                if let draft = state.draft {
                    PatientVerificationView(draft: draft,
                                            onConfirm: { state.patientConfirms() },
                                            onConcern: { state.patientRaisesConcern() })
                        .transition(transition)
                }

            case .clinicianApproval:
                if let draft = state.draft {
                    ClinicianApprovalView(draft: draft,
                                          clinicianName: state.clinicianName,
                                          patientVerified: state.patientVerified,
                                          onApprove: { state.clinicianApproves() },
                                          onBack: { state.backToReview() })
                        .transition(transition)
                }

            case .handoff(let plan, let code):
                PlanHandoffView(plan: plan, code: code,
                                activatedOnThisDevice: state.planActivatedOnThisDevice,
                                onDone: onExit)
                    .transition(transition)

            case .failed(let message):
                ClinicFailureView(message: message,
                                  canRecover: state.draft != nil,
                                  onRecover: { state.recover() },
                                  onWriteByHand: { state.startBlankDraft() },
                                  onExit: onExit)
                    .transition(transition)
            }
        }
        .animation(reduceMotion ? nil : Motion.pageEntrance, value: state.phase)
    }

    /// A gentle cross-fade rather than a push. The flow moves both ways — the patient
    /// can send it back to review — so a directional transition would lie about where
    /// it is going half the time.
    private var transition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.99))
    }
}

/// Something went wrong.
///
/// **Every failure here has a way forward, and the plan is never the casualty.** The
/// three exits are: try the step again, write the plan by hand, or leave. A clinic
/// with no signal still needs to issue plans, so "write it by hand" is always
/// offered — it is the same review screen with nothing extracted into it.
struct ClinicFailureView: View {
    let message: String
    let canRecover: Bool
    var onRecover: () -> Void
    var onWriteByHand: () -> Void
    var onExit: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    VStack(alignment: .leading, spacing: Space.s3) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 32, weight: .medium))
                            // Not `destructive`: nothing has been destroyed, and red
                            // here would read as a clinical alarm rather than a hitch.
                            .foregroundStyle(Palette.accentInk)
                            .accessibilityHidden(true)
                        Text(Copy.title)
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                        Text(message)
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)

                    VStack(spacing: Space.s3) {
                        if canRecover {
                            PrimaryButton(Copy.backToDraft) {
                                PuffleyHaptic.selection.perform()
                                onRecover()
                            }
                        } else {
                            PrimaryButton(Copy.byHand) {
                                PuffleyHaptic.selection.perform()
                                onWriteByHand()
                            }
                            TertiaryButton(Copy.tryAgain) {
                                PuffleyHaptic.selection.perform()
                                onRecover()
                            }
                        }
                        TertiaryButton(Copy.exit) {
                            PuffleyHaptic.selection.perform()
                            onExit()
                        }
                    }
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s7)
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }

    enum Copy {
        static let title = "That didn't work"
        static let backToDraft = "Back to the draft"
        static let byHand = "Write the plan by hand"
        static let tryAgain = "Start over"
        static let exit = "Leave"
    }
}

#if DEBUG
#Preview("Flow") {
    ClinicFlowView(state: ClinicSessionState(clinicianName: "Dr Amara Chen"))
}

#Preview("Failure") {
    ClinicFailureView(message: ConsultationClientError.network.message,
                      canRecover: false,
                      onRecover: {}, onWriteByHand: {}, onExit: {})
}
#endif
