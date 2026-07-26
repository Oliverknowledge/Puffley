import SwiftUI

/// Craving flow, phase `.closed` (craving-recommendation contract §4). The
/// compassionate close: `RecommendationCopy.closeLine` (warm on a pass, AVE-safe
/// on a lapse), the one after-lapse reframe when the user vaped, a short
/// transparent on-device-learning line, and the between-sessions "prepare for
/// tomorrow?" offer that routes to the existing planner.
///
/// Terminal: "Done" dismisses; "Prepare for tomorrow?" routes out and dismisses.
/// No control here re-enters a decision (M5).
struct ClosedView: View {
    @Bindable var state: CravingState

    @State private var appeared = false
    /// The on-demand replay read-model, built when the person taps "Replay this
    /// moment" (craving-replay §8). Nothing is persisted; dismissing drops it.
    @State private var replayState: ReplayState?

    var body: some View {
        ZStack {
            // The episode has closed — the weather has cleared. Calm and
            // non-punitive even after a lapse (never celebratory, never a storm).
            AtmosphericBackground(.clear)

            FittingScrollView {
                VStack(spacing: Space.s6) {
                    Spacer(minLength: Space.s7)

                    VStack(spacing: Space.s4) {
                        Text(state.closeText())
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                            .multilineTextAlignment(.center)

                        if let reframe = state.afterLapseLine {
                            Text(reframe)
                                .font(Typo.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.center)
                        }

                        Text(state.learningLine())
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkTertiary)
                            .multilineTextAlignment(.center)

                        // Inline confirmation after "Prepare for tomorrow?" — so the
                        // action always gives visible feedback, never a silent dismiss.
                        if state.prepareOutcome != nil {
                            Text(state.prepareConfirmationText())
                                .font(Typo.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.top, Space.s2)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .animation(.easeInOut(duration: 0.25), value: state.prepareOutcome)

                    Spacer(minLength: Space.s4)

                    // Prepared-action follow-through capture (personal-patterns
                    // §2/§5). Shown only when this episode began from a consented
                    // pre-arm. Quiet and secondary to the close; never blocks
                    // "Done" and never stands in for the vaping outcome.
                    if state.shouldAskPlanFollowThrough {
                        PlanFollowThroughPrompt { value in
                            state.recordPlanFollowThrough(value)
                        }
                        .padding(.horizontal, Space.s5)
                    }

                    VStack(spacing: Space.s3) {
                        PrimaryButton("Done") {
                            PuffleyHaptic.commit.perform()
                            state.finish()
                        }
                        // A calm, optional look back at the moment (craving-replay §8).
                        // Offered once an episode exists; never demanded after a lapse.
                        if state.canReplay {
                            TertiaryButton(ReplayCopy.title) {
                                PuffleyHaptic.selection.perform()
                                replayState = state.makeReplayState()
                            }
                        }
                        // Offer the pre-arm only until it's been actioned; after the
                        // tap the inline confirmation above replaces it (no dead-end).
                        if state.prepareOutcome == nil {
                            TertiaryButton("Prepare for tomorrow?") {
                                PuffleyHaptic.selection.perform()
                                state.prepareForTomorrow()
                            }
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .animation(.easeInOut(duration: 0.25), value: state.prepareOutcome)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
        .sheet(item: $replayState) { rs in
            ReplayView(state: rs)
        }
    }
}

#Preview("Closed — passed, 320pt") {
    ClosedView(state: .preview(.closed))
        .frame(width: 320)
}

#Preview("Closed — passed, 440pt") {
    ClosedView(state: .preview(.closed))
        .frame(width: 440)
}

#Preview("Closed — XXL Dynamic Type") {
    ClosedView(state: .preview(.closed))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
