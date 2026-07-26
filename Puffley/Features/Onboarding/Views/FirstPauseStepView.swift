import SwiftUI

/// S6 · First pause — end inside the product, not on a completion screen. A
/// live ~10-second breathing ring: the user experiences Puffley's core
/// behaviour once, safely, before day one. Finishing it (the ring elapsing or
/// "I feel steadier") calls `complete()` — which persists the SAME `TaperPlan`
/// as before, atomically — and the router cross-fades to Today. Terminal: no
/// back, no progress bar.
///
/// NOTE (flagged, not redesigned): the breath is a symmetric ~4s ease-in/out
/// loop and the haptic is a single soft pulse on start; the spec's asymmetric
/// inhale/exhale cadence and continuous breath-synced haptic are a later polish.
struct FirstPauseStepView: View {
    @Bindable var state: OnboardingState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breatheIn = false
    @State private var completionError: String?

    private let pauseSeconds: Double = 10

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(alignment: .leading, spacing: Space.s6) {
                OnboardingHeading("The next time you reach — try this.")

                Spacer(minLength: Space.s5)

                ring.frame(maxWidth: .infinity, alignment: .center)

                Text("Breathe. There's no rush.")
                    .font(Typo.bodyEmphasis)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)

                Spacer(minLength: Space.s5)

                if let completionError {
                    Text(completionError)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } cta: {
            if completionError != nil {
                BottomCTABar(primaryTitle: "Try again") { attemptComplete() }
            } else {
                BottomCTABar(primaryTitle: "I feel steadier") { attemptComplete() }
            }
        }
        .task { await runPause() }
    }

    private var ring: some View {
        Circle()
            .stroke(Palette.primary, lineWidth: 3)
            .frame(width: 156, height: 156)
            .scaleEffect(breatheIn ? 1.0 : 0.72)
            .opacity(breatheIn ? 1 : 0.65)
            .animation(reduceMotion ? nil : .easeInOut(duration: 4).repeatForever(autoreverses: true),
                       value: breatheIn)
            .accessibilityHidden(true)
    }

    private func runPause() async {
        if !reduceMotion {
            breatheIn = true
            PuffleyHaptic.selection.perform()
        }
        // Auto-complete once the pause elapses, if the user hasn't tapped through.
        try? await Task.sleep(for: .seconds(pauseSeconds))
        if !state.isComplete { attemptComplete() }
    }

    private func attemptComplete() {
        guard !state.isComplete else { return }
        do {
            completionError = nil
            try state.complete()
            PuffleyHaptic.commit.perform()
        } catch {
            completionError = "Something went wrong saving your plan. Try again."
        }
    }
}

#Preview("First pause") {
    FirstPauseStepView(state: .preview(step: .firstPause, baseline: "5")).frame(width: 320)
}
