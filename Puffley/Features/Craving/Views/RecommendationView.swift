import SwiftUI

/// Craving flow, phases `.recommendation` (step 0) and `.escalation` (step 1)
/// (craving-recommendation contract §4). Shows the Recovery Engine's single
/// recommendation worded by `RecommendationCopy` — a headline plus a
/// confidence-gated reason — with a primary "Start" and an "Other options"
/// affordance that lets the user run a different kind instead (the two primaries
/// plus the Tiny Actions).
///
/// No mascot and no colour hierarchy here: the recommendation is a calm
/// suggestion, never a demand.
struct RecommendationView: View {
    @Bindable var state: CravingState

    /// Decorative first-appear reveal; never gates input (`Motion.swift`).
    @State private var appeared = false
    /// Whether the "Other options" list is expanded.
    @State private var showingOptions = false
    /// Whether the optional "what's making this harder?" input sheet is presented.
    @State private var showingInput = false

    private var isEscalation: Bool { state.phase == .escalation }

    private var title: String {
        isEscalation ? state.escalationHeadline() : state.recommendationTitle()
    }

    var body: some View {
        ZStack {
            // The craving is here — the sky carries a little weather ("building").
            // Gentle, never alarming; it lifts through the pause that follows.
            AtmosphericBackground(.building)

            FittingScrollView {
                VStack(spacing: Space.s7) {
                    Spacer(minLength: Space.s7)

                    VStack(spacing: Space.s3) {
                        Text(title)
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                            .multilineTextAlignment(.center)
                        // The understanding reflection replaces the generic reason once
                        // the user has told Puffley what's making this harder.
                        Text(state.understandingMessage ?? state.recommendationReason())
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                        if state.isUnderstanding {
                            SwiftUI.ProgressView().tint(Palette.primary).padding(.top, Space.s2)
                        }
                        // The one place a clinician's plan changes what Puffley DOES,
                        // said out loud at the moment it applies.
                        if let endorsement = state.continuityEndorsement {
                            ContinuityEndorsementNote(attribution: endorsement)
                                .padding(.top, Space.s2)
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .animation(reduceMotionSafe, value: state.understandingMessage)

                    Spacer(minLength: Space.s4)

                    VStack(spacing: Space.s3) {
                        if showingOptions {
                            ForEach(state.otherOptions, id: \.code) { kind in
                                SecondaryButton(state.optionLabel(kind)) {
                                    PuffleyHaptic.selection.perform()
                                    state.start(kind: kind)
                                }
                            }
                        }

                        PrimaryButton(isEscalation ? "Try this" : "Start") {
                            PuffleyHaptic.commit.perform()
                            state.startRecommended()
                        }

                        // Optional understanding input — offered pre-intervention only,
                        // and never once a reflection is already shown (does not add an
                        // M5 interaction).
                        if state.offersUnderstanding {
                            TertiaryButton("Something making this harder?") {
                                PuffleyHaptic.selection.perform()
                                showingInput = true
                            }
                        }

                        if !showingOptions {
                            TertiaryButton("Other options") {
                                PuffleyHaptic.selection.perform()
                                withAnimation(reduceMotionSafe) { showingOptions = true }
                            }
                        }
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
        .sheet(isPresented: $showingInput) {
            UnderstandingInputView(state: state)
        }
        .fullScreenCover(isPresented: Binding(
            get: { state.showCrisisResources },
            set: { if !$0 { state.dismissCrisisResources() } })) {
            CrisisResourceView(state: state)
        }
    }

    /// The options reveal is decorative; `withAnimation(nil)` under Reduce Motion.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var reduceMotionSafe: Animation? { reduceMotion ? nil : Motion.control }
}

#Preview("Recommendation — 320pt") {
    RecommendationView(state: .preview(.recommendation))
        .frame(width: 320)
}

#Preview("Recommendation — 440pt") {
    RecommendationView(state: .preview(.recommendation))
        .frame(width: 440)
}

#Preview("Recommendation — XXL Dynamic Type") {
    RecommendationView(state: .preview(.recommendation))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}

#Preview("Escalation — 320pt") {
    RecommendationView(state: .preview(.escalation))
        .frame(width: 320)
}

#Preview("Escalation — XXL Dynamic Type") {
    RecommendationView(state: .preview(.escalation))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
