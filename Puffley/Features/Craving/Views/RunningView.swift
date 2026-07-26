import SwiftUI

/// Craving flow, phase `.running` (craving-recommendation contract §4). One
/// screen with three shapes, switched on `state.runningKind`:
///
/// - `.delay` — the timed pause, now a guided breathing exercise: the
///   `BreathingPacer` (an expand/contract orb with the mascot, and the time left),
///   `state.tick()` every second (rule 2), and an "I'm done waiting" out. The
///   best-effort completion notification + Live Activity are scheduled by
///   `CravingState` (not regressed).
/// - `.hold` — the untimed "hold, it passes": the mascot + calm copy + a manual
///   "I'm through it" done. No timer, no scheduling.
/// - `.tinyAction` — a light runner: the action's label + symbol + a "Done".
///
/// The delay branch is the only animated one (the mascot's ~4s breathing loop);
/// hold/tiny are static. All three route to `.outcome` via
/// `state.finishRunningRound()`.
struct RunningView: View {
    @Bindable var state: CravingState

    @State private var isBreathing = false
    @State private var appeared = false
    @State private var ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            background

            FittingScrollView {
                VStack(spacing: Space.s6) {
                    Spacer(minLength: Space.s7)

                    content

                    Spacer(minLength: Space.s4)

                    SecondaryButton(doneTitle) {
                        PuffleyHaptic.commit.perform()
                        state.finishRunningRound()
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true; state.tick() }
        .onReceive(ticker) { _ in state.tick() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { state.tick() }
        }
    }

    /// The signature "weather it" backdrop. On a timed `.delay` the sky is an
    /// overcast that visibly **lifts** as the pause is waited out
    /// (`ClearingSky(progress:)`); the untimed hold rests on a hopeful `clearing`
    /// sky; a Tiny Action on a calm `clear` one. Reduce Motion is handled inside
    /// `ClearingSky` / `AtmosphericBackground` (staged / static — no continuous motion).
    @ViewBuilder private var background: some View {
        switch state.runningKind {
        case .hold:            AtmosphericBackground(.clearing)
        case .tinyAction:      AtmosphericBackground(.clear)
        default:               ClearingSky(progress: state.delayProgress)
        }
    }

    // MARK: - Per-kind content

    @ViewBuilder private var content: some View {
        switch state.runningKind {
        case .hold:
            breathingMascot
            copy("Hold. It passes.", "You don't have to do anything. Just stay with it a moment.")
        case .tinyAction(let id):
            let action = state.availableTinyActions.first { $0.id == id }
            Image(systemName: action?.systemImage ?? "sparkles")
                .font(.system(size: 56, weight: .regular))
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            copy(action?.label ?? "One small thing", "Give the craving something else to do.")
        default:
            // `.delay` (and the safe fallback): a guided breathing exercise for the
            // pause. The countdown keeps running underneath; the time left is shown
            // inside the pacer, so the wait becomes something calming to *do*.
            BreathingPacer(remaining: formattedRemaining, settling: state.delayProgress >= 0.92)
            copy(nil, "This will pass. Breathe with Puffley.")
        }
    }

    private var breathingMascot: some View {
        PuffleyMascot(.attentive, size: 72)
            .scaleEffect(isBreathing ? 1.05 : 0.95)
            .opacity(isBreathing ? 1 : 0.88)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) {
                    isBreathing = true
                }
            }
    }

    @ViewBuilder private func copy(_ title: String?, _ subtitle: String) -> some View {
        VStack(spacing: Space.s3) {
            if let title {
                Text(title)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .multilineTextAlignment(.center)
            }
            Text(subtitle)
                .font(Typo.callout)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, Space.s5)
    }

    // MARK: - Helpers

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var doneTitle: String {
        switch state.runningKind {
        case .hold: return "I'm through it"
        case .tinyAction: return "Done"
        default: return "I'm done waiting"
        }
    }

    private var formattedRemaining: String {
        let totalSeconds = max(0, Int(state.remaining.rounded()))
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

#Preview("Running — delay, 320pt") {
    RunningView(state: .preview(.running, remaining: 240))
        .frame(width: 320)
}

#Preview("Running — delay, 440pt") {
    RunningView(state: .preview(.running, remaining: 240))
        .frame(width: 440)
}

#Preview("Running — delay, XXL Dynamic Type") {
    RunningView(state: .preview(.running, remaining: 240))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
