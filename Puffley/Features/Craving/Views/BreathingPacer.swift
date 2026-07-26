import SwiftUI

/// A guided breathing pacer for the timed delay — turns the wait into an active
/// "breathe with Puffley" exercise instead of watching a countdown. The orb (with
/// the mascot) expands on the inhale and contracts on a longer, calming exhale
/// (in 4s · hold 2s · out 6s — the longer exhale settles the body). The delay's
/// own countdown keeps running in `CravingState`; this view only paces the breath
/// and shows the time left. Respects Reduce Motion with a calm, static state.
struct BreathingPacer: View {
    /// The delay's remaining time, already formatted (e.g. "04:32").
    let remaining: String
    /// True in the last moments of the pause — the mascot settles as the sky clears.
    var settling: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 0.7
    @State private var phase: Phase = .inhale

    private enum Phase {
        case inhale, hold, exhale
        var label: String {
            switch self {
            case .inhale: "Breathe in"
            case .hold:   "Hold"
            case .exhale: "Breathe out"
            }
        }
    }

    var body: some View {
        VStack(spacing: Space.s5) {
            ZStack {
                Circle()
                    .fill(Palette.accent.opacity(0.12))
                    .frame(width: 240, height: 240)
                    .scaleEffect(scale)
                Circle()
                    .fill(Palette.accent.opacity(0.16))
                    .frame(width: 168, height: 168)
                    .scaleEffect(scale)
                PuffleyMascot(settling ? .settled : .attentive, size: 88)
                    .scaleEffect(scale)
            }
            .frame(height: 260)
            .accessibilityHidden(true)

            Text(reduceMotion ? "Breathe slowly, in and out" : phase.label)
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.4), value: phase)

            Text("\(remaining) left")
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Breathing exercise. Breathe in and out slowly with Puffley. \(remaining) left.")
        .task {
            // Reduce Motion: rest at a calm, expanded size — no pulsing.
            guard !reduceMotion else { scale = 0.85; return }
            await pace()
        }
    }

    /// Loop the breath cadence until the view goes away (`.task` cancels on
    /// disappear, ending the delay round).
    private func pace() async {
        while !Task.isCancelled {
            phase = .inhale
            // A single, gentle breath cue at the top of each inhale — a guided-
            // breathing pulse (as in Apple's Mindfulness), not a passive buzz. Only
            // on the animated path: Reduce Motion returns before `pace()` runs, so
            // those users get the calm static sky with no haptics at all.
            PuffleyHaptic.selection.perform()
            withAnimation(.easeInOut(duration: 4)) { scale = 1.0 }
            try? await Task.sleep(for: .seconds(4))
            if Task.isCancelled { return }

            phase = .hold
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }

            phase = .exhale
            withAnimation(.easeInOut(duration: 6)) { scale = 0.7 }
            try? await Task.sleep(for: .seconds(6))
        }
    }
}

#Preview("Breathing pacer") {
    ZStack {
        Palette.accentTint.ignoresSafeArea()
        BreathingPacer(remaining: "04:32")
    }
}
