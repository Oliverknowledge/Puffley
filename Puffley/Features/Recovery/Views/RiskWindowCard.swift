import SwiftUI

/// The recovery insight surface (recovery-engine contract §5, §7, §8). Renders
/// the calm observation — headline, evidence line, a quiet confidence indicator,
/// and a "How was this calculated?" affordance — and, beneath it, whichever of
/// the offer or the prepared state applies. In `.minimal` mode it drops every
/// interpretation and shows only the always-available manual delay control.
///
/// All engine-derived sentences come from `RecoveryCopy`; this view adds no
/// behavioural or causal claim of its own. When the engine has nothing safe to
/// say (`riskWindow == nil`) it shows a calm learning state, never a fabricated
/// window (contract §3, §7).
public struct RiskWindowCard: View {
    private let state: RecoveryState
    private let onManualPrepare: (() -> Void)?
    private let onPrepareWithClaude: (() -> Void)?
    /// When Puffley has earned enough trust in this context, the prominent
    /// "Prepare with Claude" setup CTA collapses into a quiet "Adjust" affordance —
    /// the plan is already kept ready, so the user only edits. Progressive autonomy.
    private let autonomyTrusted: Bool

    @State private var showingEvidence = false

    /// - Parameters:
    ///   - onManualPrepare: wired by the orchestrator to the existing manual delay
    ///     entry point; shown in Minimal mode and as the always-open fallback.
    ///   - onPrepareWithClaude: opens the Claude preparation planner. Shown only
    ///     when a qualifying window exists (claude-planner-api-contract §9). `nil`
    ///     hides the entry entirely.
    public init(state: RecoveryState,
                onManualPrepare: (() -> Void)? = nil,
                onPrepareWithClaude: (() -> Void)? = nil,
                autonomyTrusted: Bool = false) {
        self.state = state
        self.onManualPrepare = onManualPrepare
        self.onPrepareWithClaude = onPrepareWithClaude
        self.autonomyTrusted = autonomyTrusted
    }

    public var body: some View {
        Group {
            if state.mode == .minimal {
                minimalCard
            } else {
                VStack(spacing: Space.s4) {
                    insightCard
                    if let preparation = state.activePreparation {
                        PreparedStateView(preparation: preparation) { state.cancelPreparation() }
                    } else if state.showsOffer {
                        PreparationOfferView(state: state)
                    }
                }
            }
        }
        .sheet(isPresented: $showingEvidence) {
            EvidenceSheet(evidence: state.insight.evidence)
        }
    }

    // MARK: Insight

    @ViewBuilder
    private var insightCard: some View {
        if state.preparationPlan.effectiveWindow != nil {
            windowCard
        } else {
            learningCard
        }
    }

    private var headline: String { RecoveryCopy.headline(state.insight, mode: state.mode) }
    private var evidenceLine: String { RecoveryCopy.evidenceLine(state.insight, mode: state.mode) }
    private var comparisonLine: String { RecoveryCopy.comparisonLine(state.insight.comparison) }

    private var windowCard: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                    Label {
                        Text("Your rhythm")
                            .font(Typo.subhead)
                            .foregroundStyle(Palette.inkSecondary)
                    } icon: {
                        Image(systemName: "clock")
                            .foregroundStyle(Palette.primary)
                    }
                    Spacer(minLength: Space.s2)
                    confidenceIndicator
                }

                if !headline.isEmpty {
                    Text(headline)
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !evidenceLine.isEmpty {
                    Text(evidenceLine)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !comparisonLine.isEmpty {
                    Text(comparisonLine)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.s1)
                }

                // The closed loop, made legible on the plan itself: when the shared
                // model moved the window, say why, grounded in real episodes.
                if let changeReason = state.planChangeReason {
                    HStack(alignment: .top, spacing: Space.s2) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.primary)
                            .accessibilityHidden(true)
                        Text(changeReason)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.primaryTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .padding(.top, Space.s1)
                }

                if let onPrepareWithClaude {
                    if autonomyTrusted {
                        // Trusted: the plan is kept ready automatically — the manual
                        // "Prepare with Claude" CTA collapses to a quiet edit link.
                        HStack(spacing: Space.s2) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Palette.primary)
                                .accessibilityHidden(true)
                            Text("Puffley keeps this plan ready for you.")
                                .font(Typo.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.top, Space.s2)
                        TertiaryButton("Adjust the plan") {
                            PuffleyHaptic.selection.perform()
                            onPrepareWithClaude()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        PrimaryButton("Prepare with Claude") {
                            PuffleyHaptic.commit.perform()
                            onPrepareWithClaude()
                        }
                        .padding(.top, Space.s2)
                    }
                }

                TertiaryButton("How was this calculated?") { showingEvidence = true }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
    }

    private var learningCard: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)

                let learning = RecoveryCopy.learningState(state.insight, mode: state.mode)
                if !learning.isEmpty {
                    Text(learning)
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let manual = onManualPrepare {
                    TertiaryButton("Start a delay now") { manual() }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Minimal

    private var minimalCard: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("A delay is always one tap away.")
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let manual = onManualPrepare {
                    PrimaryButton("Start a delay") {
                        PuffleyHaptic.commit.perform()
                        manual()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Confidence

    /// A quiet, non-punitive dot (contract §2 "quiet confidence indicator"):
    /// filled for `.established`, hollow for `.tentative`, hidden otherwise. No
    /// alarm colour — `primary` only. The meaning rides on the accessibility label.
    @ViewBuilder
    private var confidenceIndicator: some View {
        switch state.insight.confidence {
        case .established:
            Circle()
                .fill(Palette.primary)
                .frame(width: 8, height: 8)
                .accessibilityLabel("Confidence: established")
        case .tentative:
            Circle()
                .strokeBorder(Palette.primary, lineWidth: 1.5)
                .frame(width: 8, height: 8)
                .accessibilityLabel("Confidence: still forming")
        case .insufficient:
            EmptyView()
        }
    }

    private var accessibilitySummary: String {
        RecoveryCopy.accessibilitySummary(state.insight, mode: state.mode)
    }
}

#if DEBUG
#Preview("RiskWindow — established + offer") {
    ScrollView {
        RiskWindowCard(state: .preview(.offerVisible), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — tentative") {
    ScrollView {
        RiskWindowCard(state: .preview(.tentativeWindow), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — prepared") {
    ScrollView {
        RiskWindowCard(state: .preview(.prepared), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — comparison") {
    ScrollView {
        RiskWindowCard(state: .preview(.comparisonVisible), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — sparse") {
    ScrollView {
        RiskWindowCard(state: .preview(.sparse), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — unstable logging") {
    ScrollView {
        RiskWindowCard(state: .preview(.unstableLogging), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — minimal") {
    ScrollView {
        RiskWindowCard(state: .preview(.minimal), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — empty") {
    ScrollView {
        RiskWindowCard(state: .preview(.empty), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("RiskWindow — XXL Dynamic Type") {
    ScrollView {
        RiskWindowCard(state: .preview(.offerVisible), onManualPrepare: {})
            .padding(Space.s5)
    }
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility2)
}
#endif
