import SwiftUI

/// The Reflection screen — the taper-loop closer. Reviews today's actual
/// count against today's target, lets the user confirm or adjust tomorrow's
/// number, and (when the trailing-7-day condition holds) surfaces the
/// consent-gated behavioural re-anchor offer.
///
/// **Mascot placement:** `.settled`, greeting-only, at the very top of the
/// scrollable content — one of the few screens the mascot is allowed on
/// (`docs/ui-spec.md` §7, "Reflection — greeting only, at the top, before
/// the numbers"). It never sits in the same container as `todayCount` /
/// `todayTarget`: those live inside `ReflectionStatsRow`, a wholly separate
/// view several `VStack` children below the greeting.
///
/// **Layout technique:** identical to `TodayView`/`OnboardingScaffold` — the
/// scrollable review content and the pinned "Confirm" CTA are siblings in an
/// outer `VStack`, with the CTA outside the `ScrollView`. That keeps Confirm
/// visible without scrolling at every device height, including iPhone SE
/// (375×667), rather than relying on content being short enough to fit.
///
/// See `docs/phase-4-api-contract.md` "Agent A — Reflection UI",
/// `docs/ui-spec.md` §8.5.
public struct ReflectionView: View {
    @Bindable private var state: ReflectionState

    /// The curve's original prefill for tomorrow, captured once at
    /// creation so the "Suggested: N" line stays meaningful even after the
    /// user adjusts `state.tomorrowTarget` — and refreshed after a
    /// successful re-anchor, the one event that legitimately moves what
    /// "suggested" means.
    @State private var suggestedTomorrowTarget: Int

    @State private var errorMessage: String?

    /// Drives the decorative v2 page-entrance (opacity + 12→0 offset) on first
    /// appear, degrading to instant under Reduce Motion via `pageEntrance(_:)`.
    @State private var appeared = false

    public init(state: ReflectionState) {
        self.state = state
        self._suggestedTomorrowTarget = State(initialValue: state.tomorrowTarget)
    }

    public var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: Space.s6) {
                        greeting

                        if state.alreadyReflectedToday {
                            AlreadyReflectedCard()
                        } else {
                            ReflectionStatsRow(
                                actual: state.todayCount,
                                target: state.todayTarget,
                                containsEstimates: state.todayContainsEstimates
                            )

                            if state.reanchorOffer != nil {
                                ReanchorOfferCard(onAccept: acceptReanchorTapped, onDecline: state.declineReanchor)
                            }

                            TomorrowTargetControl(value: $state.tomorrowTarget, suggested: suggestedTomorrowTarget)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Space.s5)
                    .padding(.top, Space.s6)
                    .padding(.bottom, Space.s4)
                    .pageEntrance(appeared)
                }

                if !state.alreadyReflectedToday {
                    bottomControls
                }
            }
        }
        .onAppear { appeared = true }
        .alert("Couldn't save", isPresented: isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Scrollable content

    private var greeting: some View {
        VStack(spacing: Space.s3) {
            SpeechBubble("How did today go?")
            PuffleyMascot(.settled, size: 72)
        }
    }

    // MARK: Pinned bottom control

    /// The single primary action, in a `BottomCTABar` for visual consistency
    /// with onboarding (ui-spec-v2 §5, §10 propagation). Deliberately kept as a
    /// sibling BELOW the `ScrollView` — NOT attached via `.safeAreaInset` — so
    /// the ScrollView's frame does not extend under the bar and "Confirm" keeps
    /// a real, non-collapsed slot at every device height including SE 375×667,
    /// the invariant `ReflectionOverflowRegressionTests` measures.
    private var bottomControls: some View {
        BottomCTABar(primaryTitle: "Confirm", primaryAction: confirmTapped)
    }

    // MARK: Actions

    private var isShowingError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func confirmTapped() {
        // Commit feedback, matching every other primary CTA (onboarding,
        // craving) so confirming tomorrow's number feels the same everywhere
        // (`docs/ui-spec-v2.md` §6 — medium tap on commit).
        PuffleyHaptic.commit.perform()
        do {
            try state.submit()
        } catch {
            errorMessage = "Tomorrow's limit couldn't be saved. Please try again."
        }
    }

    private func acceptReanchorTapped() {
        PuffleyHaptic.commit.perform()
        do {
            try state.acceptReanchor()
            suggestedTomorrowTarget = state.tomorrowTarget
        } catch {
            errorMessage = "The pace couldn't be reset. Please try again."
        }
    }
}

// MARK: - Previews

#Preview("Reflection — normal, 320pt") {
    ReflectionView(state: .preview())
        .frame(width: 320)
}

#Preview("Reflection — normal, 440pt") {
    ReflectionView(state: .preview())
        .frame(width: 440)
}

#Preview("Reflection — normal, iPhone SE (375×667)") {
    ReflectionView(state: .preview())
        .frame(width: 375, height: 667)
}

#Preview("Reflection — behavioural offer, 320pt") {
    ReflectionView(state: .preview(offer: true))
        .frame(width: 320)
}

#Preview("Reflection — behavioural offer, 440pt") {
    ReflectionView(state: .preview(offer: true))
        .frame(width: 440)
}

#Preview("Reflection — already reflected, 320pt") {
    ReflectionView(state: .preview(alreadyReflected: true))
        .frame(width: 320)
}

#Preview("Reflection — already reflected, 440pt") {
    ReflectionView(state: .preview(alreadyReflected: true))
        .frame(width: 440)
}

#Preview("Reflection — Dynamic Type XXL") {
    ReflectionView(state: .preview())
        .frame(width: 375)
        .dynamicTypeSize(.xxxLarge)
}
