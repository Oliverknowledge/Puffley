import SwiftUI

/// The Progress screen — "Am I gradually vaping less?"
/// `docs/ui-spec.md` §8.6, `docs/phase-5-api-contract.md` "Agent A".
///
/// **No mascot.** ui-spec §7 bans the companion character anywhere near a
/// consumption number, and this whole screen is one — no such component is
/// instantiated here, in any state.
///
/// **No gamified consecutive-day continuity indicator.** This screen and the
/// rest of `Features/Progress` name no such concept, in code or copy.
///
/// This view renders `state.report` only — it never queries a store or
/// derives analytics itself (that's Agent B's `ProgressAnalytics`, reached
/// only through `ProgressState`).
///
/// Layout technique: unlike Today/Reflection there is no pinned bottom CTA
/// on Progress (it's a tab destination, not a flow step), so the whole
/// screen is one `ScrollView` — nothing to pin. Cards stack with `space6`
/// between them per `docs/ui-spec.md` §3.
public struct ProgressView: View {
    private let state: ProgressState
    /// Orchestrator-injected recovery insight surface (the RiskWindowCard),
    /// mounted at the top of Progress — the analytical "what Puffley learned"
    /// home (recovery-engine contract §9). Optional and additive: `nil` leaves
    /// the screen exactly as it was.
    private let recoveryHeader: AnyView?

    /// Drives the decorative `.pageEntrance` reveal on first appear
    /// (`docs/ui-spec-v2.md` §6). Purely visual — never gates the content.
    @State private var appeared = false

    /// The clinician's plan, when one is active. Supplies the target shown beside this
    /// week's change, and nothing else — the rest of the screen is the person's own
    /// data whether or not a clinician is involved.
    private var continuityPlan: ContinuityPlan?
    /// Rendered after the data — the NHS signpost. A route out belongs at the end of
    /// what someone came to read, not between two of their own numbers.
    private var footer: AnyView?

    public init(state: ProgressState, recoveryHeader: AnyView? = nil,
                continuityPlan: ContinuityPlan? = nil,
                footer: AnyView? = nil) {
        self.state = state
        self.recoveryHeader = recoveryHeader
        self.continuityPlan = continuityPlan
        self.footer = footer
    }

    public var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            ScrollView {
                // Ordered as a reader would want it: where am I (hero), what does that
                // look like (chart), what did I do that worked (the filled card), and
                // what has Puffley noticed (tiles) — narrowing from summary to detail.
                VStack(alignment: .leading, spacing: Space.s6) {
                    header

                    if let recoveryHeader {
                        recoveryHeader
                    }

                    OnPlanHeroCard(report: state.report,
                                   clinicianTarget: continuityPlan?.taper?.targetPerDay?.value,
                                   clinician: ContinuityAuthority.clinicianName(plan: continuityPlan))

                    if state.report.hasEnoughForChart {
                        ProgressChartCard(days: state.report.days,
                                          accessibilitySummary: state.report.accessibilitySummary)
                    } else {
                        ProgressEmptyStateCard()
                    }

                    // Absent at zero — a filled card is the loudest thing on the screen,
                    // and "0 cravings passed" is not what it should be saying.
                    if state.cravingWeek.cravingsDelayed > 0 {
                        WhatsWorkingCard(metrics: state.cravingWeek)
                    } else {
                        CravingsDelayedCard(metrics: state.cravingWeek)
                    }

                    // The mockup's two pattern tiles are deliberately NOT here: the
                    // Recovery Passport above already states "what you lean on" and
                    // "hardest moments" from the same `PassportBuilder` facts, and the
                    // same finding in two places on one screen is the repetition this
                    // app's own messaging audit exists to catch.

                    BaselineComparisonCard(baseline: state.report.baseline)

                    // The NHS route last, as in the mockup — a signpost belongs after
                    // the person has seen their own data, not interrupting it.
                    if let footer { footer }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }

    /// Editorial hero heading (`docs/ui-spec-v2.md` §3, §5): a left-aligned
    /// `display` question with a quiet lead line, generous top whitespace.
    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            // "Your recovery, today" rather than the old question. The screen now opens
            // with an answer — days on plan — so a headline that still asked the
            // question would be answered two lines below itself.
            Text("Your recovery, today")
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your last two weeks at a glance.")
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Previews

#Preview("Progress — empty, 320pt") {
    ProgressView(state: .preview(.empty))
        .frame(width: 320)
}

#Preview("Progress — empty, 440pt") {
    ProgressView(state: .preview(.empty))
        .frame(width: 440)
}

#Preview("Progress — sparse, 320pt") {
    ProgressView(state: .preview(.sparse))
        .frame(width: 320)
}

#Preview("Progress — sparse, 440pt") {
    ProgressView(state: .preview(.sparse))
        .frame(width: 440)
}

#Preview("Progress — normal, 320pt") {
    ProgressView(state: .preview(.normal))
        .frame(width: 320)
}

#Preview("Progress — normal, 440pt") {
    ProgressView(state: .preview(.normal))
        .frame(width: 440)
}

#Preview("Progress — improving, 320pt") {
    ProgressView(state: .preview(.improving))
        .frame(width: 320)
}

#Preview("Progress — improving, 440pt") {
    ProgressView(state: .preview(.improving))
        .frame(width: 440)
}

#Preview("Progress — flat, 320pt") {
    ProgressView(state: .preview(.flat))
        .frame(width: 320)
}

#Preview("Progress — flat, 440pt") {
    ProgressView(state: .preview(.flat))
        .frame(width: 440)
}

#Preview("Progress — worsening, 320pt") {
    ProgressView(state: .preview(.worsening))
        .frame(width: 320)
}

#Preview("Progress — worsening, 440pt") {
    ProgressView(state: .preview(.worsening))
        .frame(width: 440)
}

#Preview("Progress — previousWeekZero, 320pt") {
    ProgressView(state: .preview(.previousWeekZero))
        .frame(width: 320)
}

#Preview("Progress — previousWeekZero, 440pt") {
    ProgressView(state: .preview(.previousWeekZero))
        .frame(width: 440)
}

#Preview("Progress — largeCounts, 320pt") {
    ProgressView(state: .preview(.largeCounts))
        .frame(width: 320)
}

#Preview("Progress — largeCounts, 440pt") {
    ProgressView(state: .preview(.largeCounts))
        .frame(width: 440)
}

#Preview("Progress — iPhone SE (375×667)") {
    ProgressView(state: .preview(.normal))
        .frame(width: 375, height: 667)
}

#Preview("Progress — Dynamic Type XXL") {
    ProgressView(state: .preview(.normal))
        .frame(width: 375)
        .dynamicTypeSize(.xxxLarge)
}
