import SwiftUI

/// The one proactive surface the Real-World Recovery Agent may show: a single,
/// calm, cancellable nudge. It states what Puffley noticed, offers the prepared
/// pause, and — crucially — shows *why it appeared* (the visible provenance),
/// grounded in a past pattern. Never predictive, never coercive; "Not now" is
/// always one tap away.
struct AgentNudgeView: View {
    @Bindable var state: RealWorldAgentState

    var body: some View {
        if let nudge = state.pendingNudge {
            card {
                switch nudge.autonomy {
                case .trusted:  trustedBody(nudge)     // Puffley earned it — the ask shrinks.
                case .adaptive: adaptiveBody(nudge)    // life changed — curious again.
                default:        standardBody(nudge)    // learning / assisted — asks fully.
                }
            }
        }
    }

    /// Shared card chrome so every stage sits in the same calm container.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: Space.s5) { content() }
            .padding(Space.s5)
            .frame(maxWidth: .infinity)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1))
            .padding(.horizontal, Space.s5)
            .accessibilityElement(children: .contain)
    }

    // MARK: - Learning / Assisted — the full ask (Puffley is still earning trust)

    @ViewBuilder private func standardBody(_ nudge: RealWorldAgentState.Nudge) -> some View {
        PuffleyMascot(.attentive, size: 96)
        VStack(spacing: Space.s2) {
            eyebrow("Puffley noticed")
            headline(nudge.reason)
        }
        if !nudge.interpretation.isEmpty { readBlock(nudge.interpretation, nudge.alternative) }
        Text("Start your prepared 5-minute pause?")
            .font(Typo.body).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center)
        whyRow(nudge.whyLine)
        actions(primary: "Start my pause", secondary: "Not now")
    }

    // MARK: - Trusted — Puffley already did the work; the surface is smallest here

    @ViewBuilder private func trustedBody(_ nudge: RealWorldAgentState.Nudge) -> some View {
        PuffleyMascot(.settled, size: 96)
        VStack(spacing: Space.s2) {
            eyebrow("Puffley handled this")
            headline("Your 5‑minute pause is ready to go.")
            familiarityTag("This pattern’s held steady, so I’ll get it ready for you from now on.")
        }
        // A single quiet line of reasoning — a trusted companion doesn't over-explain.
        if !nudge.interpretation.isEmpty {
            Text(nudge.interpretation)
                .font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        actions(primary: "Start it", secondary: "Not now")
    }

    // MARK: - Adaptive — a settled pattern shifted; drop certainty and ask once

    @ViewBuilder private func adaptiveBody(_ nudge: RealWorldAgentState.Nudge) -> some View {
        PuffleyMascot(.attentive, size: 96)
        VStack(spacing: Space.s2) {
            eyebrow("Puffley’s less sure lately")
            headline("Something feels different from your usual pattern.")
        }
        Text("Was this the same kind of moment, or has something changed? I’ll keep your pause here either way.")
            .font(Typo.body).foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        if !nudge.interpretation.isEmpty { readBlock(nudge.interpretation, nudge.alternative) }
        actions(primary: "Start my pause", secondary: "Something’s changed")
    }

    // MARK: - Shared pieces

    private func eyebrow(_ text: String) -> some View {
        Text(text).font(Typo.subhead).foregroundStyle(Palette.inkTertiary)
    }
    private func headline(_ text: String) -> some View {
        Text(text).font(Typo.title2).foregroundStyle(Palette.inkPrimary)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func actions(primary: String, secondary: String) -> some View {
        VStack(spacing: Space.s3) {
            PrimaryButton(primary) { PuffleyHaptic.commit.perform(); state.accept() }
            TertiaryButton(secondary) { PuffleyHaptic.selection.perform(); state.dismiss() }
        }
    }

    /// A compact, high-contrast tag sitting under the headline so the
    /// "winding down as I learn you" signal is visible in the peak, not buried.
    private func familiarityTag(_ text: String) -> some View {
        HStack(spacing: Space.s2) {
            Image(systemName: "checkmark.seal")
                .foregroundStyle(Palette.primary)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.footnote)
                .foregroundStyle(Palette.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s2)
        .background(Palette.primaryTint, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }

    /// The reasoning, made visible — the heart of the moment. Puffley shows which
    /// of the person's OWN past moments today resembles (Claude's cross-evidence
    /// read), and, honestly, the competing reading — so it stays an offer, never a
    /// verdict. This is the beat that makes the AI feel essential rather than a rule.
    private func readBlock(_ interpretation: String, _ alternative: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Palette.primary)
                    .accessibilityHidden(true)
                Text("Puffley’s read")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.primary)
            }
            Text(interpretation)
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let alternative, !alternative.isEmpty {
                Text(alternative)
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.primaryTint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The provenance line — quiet, evidence-tagged, always answering "why now?".
    private func whyRow(_ line: String) -> some View {
        HStack(alignment: .top, spacing: Space.s2) {
            Image(systemName: "location.circle")
                .foregroundStyle(Palette.primary)
                .accessibilityHidden(true)
            Text(line)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s3)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// The nudge presented in a sheet over the app — a calm backdrop, vertically
/// centred, scrollable so it fits at accessibility text sizes.
struct AgentNudgeSheet: View {
    @Bindable var state: RealWorldAgentState

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                AgentNudgeView(state: state)
                    .padding(.top, Space.s6)
                    .padding(.bottom, Space.s5)
            }
        }
    }
}

/// A DEBUG-only container so the nudge can be presented and screenshotted over a
/// calm backdrop without wiring the full sensing stack.
struct RealWorldAgentDemoView: View {
    @Bindable var state: RealWorldAgentState

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            AgentNudgeView(state: state)
        }
    }
}

#if DEBUG
#Preview("Agent nudge — leaving work") {
    RealWorldAgentDemoView(state: .demoLeavingWork())
}

#Preview("Agent nudge — XXL") {
    RealWorldAgentDemoView(state: .demoLeavingWork())
        .environment(\.dynamicTypeSize, .accessibility2)
}
#endif
