import SwiftUI

/// "A slip is data, not a reset." The evidence-based counter to the Abstinence
/// Violation Effect (Marlatt): the shame + "I've failed" reaction after a single
/// lapse is what turns a slip into a full relapse. So the moment a person is most
/// likely to delete the app, Puffley does the opposite of every streak tracker —
/// it keeps the trajectory intact, treats the slip as evidence, and shows how it
/// revises tomorrow's strategy (a live Claude proposal, disposed by the engine).
/// Non-punitive, non-causal, observational.
struct SlipRecoveryView: View {
    let result: StrategyReviewResult
    var onDone: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    reassurance
                    section("What I noticed", result.provenance, tint: Palette.inkSecondary)
                    changesCard
                    section("What I'm still not sure about", result.uncertainty, tint: Palette.inkSecondary)
                    if let onDone {
                        PrimaryButton("Keep going") { PuffleyHaptic.commit.perform(); onDone() }
                            .padding(.top, Space.s2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Space.s3) {
            PuffleyMascot(.settled, size: 52)
            Text("A slip is information, not a reset.")
                .font(Typo.display).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The AVE counter — keep the trajectory, refuse the shame spiral.
    private var reassurance: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("You vaped this time — and your progress is intact. One moment doesn't erase the days behind it.")
                .font(Typo.title2).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("What matters is what it tells Puffley about how to help next time.")
                .font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.primaryTint))
    }

    private func section(_ title: String, _ body: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(title).font(Typo.subhead).foregroundStyle(Palette.inkTertiary)
            Text(body).font(Typo.body).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The slip made productive — what it changes for tomorrow (or an honest no-change).
    private var changesCard: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Image(systemName: result.changed ? "arrow.triangle.2.circlepath" : "pause.circle")
                    .foregroundStyle(result.changed ? Palette.primary : Palette.inkTertiary)
                    .accessibilityHidden(true)
                Text("What this changes for tomorrow")
                    .font(Typo.subhead).foregroundStyle(result.changed ? Palette.primary : Palette.inkTertiary)
                Spacer(minLength: 0)
                Text(result.changed ? "Plan updated" : "No change yet")
                    .font(Typo.caption).foregroundStyle(result.changed ? Palette.primary : Palette.inkTertiary)
                    .padding(.horizontal, Space.s3).padding(.vertical, Space.s1)
                    .background(Capsule().fill(result.changed ? Palette.primaryTint : Palette.surfaceSunken))
            }
            Text(StrategyView.describe(result.applied))
                .font(Typo.body).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(result.changed ? Palette.primaryTint : Palette.surfaceSunken))
    }
}

#if DEBUG
#Preview("Slip recovery") {
    SlipRecoveryView(result: StrategyReviewResult(
        applied: .triggerShiftDetected(HighRiskContext(placeLabel: "work", startHour: 15, endHour: 18,
                                                       confidence: .medium, supportingEvidenceIDs: [])),
        changed: true,
        provenance: "This slip came at the end of a stressful late afternoon at work, like the harder days before it.",
        uncertainty: "It's not yet clear whether an earlier pause would have landed differently.",
        understanding: "Late-afternoon work stress tends to be your harder window."), onDone: {})
}
#endif
