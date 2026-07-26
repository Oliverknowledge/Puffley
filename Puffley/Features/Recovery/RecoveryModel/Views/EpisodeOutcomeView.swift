import SwiftUI

/// The closed loop, made visible. After a meaningful episode Puffley shows three
/// connected sections — What happened · What Puffley learned · What changes next —
/// and never descriptive output without stating whether the system actually
/// changed. This is what turns "the model updated" into something the user can see.
struct EpisodeOutcomeView: View {
    @Bindable var state: RecoveryLoopState
    /// Present as a dismissible screen when set (from the app); nil in previews.
    var onDone: (() -> Void)? = nil
    /// The loop's continuation — carry the person forward to tomorrow's plan when
    /// the plan actually changed, instead of dead-ending on "Done".
    var onSeePlan: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            if let outcome = state.lastOutcome {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s6) {
                        header
                        section(number: "1", title: "What happened", body: outcome.whatHappened,
                                tint: Palette.inkSecondary)
                        section(number: "2", title: "What Puffley learned", body: outcome.whatLearned,
                                tint: Palette.inkSecondary)
                        changesNext(outcome)
                        if let onDone {
                            VStack(spacing: Space.s3) {
                                // Continuation: when tomorrow's plan actually moved,
                                // the primary action goes *forward* to it.
                                if outcome.planUpdated, let onSeePlan {
                                    PrimaryButton("See tomorrow's plan") {
                                        PuffleyHaptic.commit.perform()
                                        onSeePlan()
                                    }
                                    TertiaryButton("Done") { onDone() }
                                } else {
                                    PrimaryButton("Done") {
                                        PuffleyHaptic.commit.perform()
                                        onDone()
                                    }
                                }
                            }
                            .padding(.top, Space.s4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.s5)
                    .padding(.vertical, Space.s7)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: Space.s3) {
            PuffleyMascot(.settled, size: 56)
            Text("This moment, and what it changed")
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(number: String, title: String, body: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(number)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkOnColor)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Palette.primary))
                Text(title)
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkTertiary)
            }
            Text(body)
                .font(Typo.body)
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The third section carries the loop's honesty: it says whether tomorrow's
    /// plan changed, whether a question would help, or that nothing changed yet.
    private func changesNext(_ outcome: RecoveryLoopState.Outcome) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Text("3")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkOnColor)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(outcome.changed ? Palette.primary : Palette.inkTertiary))
                Text("What changes next")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkTertiary)
                Spacer(minLength: 0)
                statusChip(outcome.changed)
            }
            Text(outcome.whatChangesNext)
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(outcome.changed ? Palette.primaryTint : Palette.surfaceSunken))
    }

    private func statusChip(_ changed: Bool) -> some View {
        Text(changed ? "Plan updated" : "No change yet")
            .font(Typo.caption)
            .foregroundStyle(changed ? Palette.primary : Palette.inkTertiary)
            .padding(.horizontal, Space.s3)
            .padding(.vertical, Space.s1)
            .background(Capsule().fill(changed ? Palette.primaryTint : Palette.surfaceSunken))
    }
}

#if DEBUG
#Preview("Loop outcome — plan updated") {
    EpisodeOutcomeView(state: .demo(changed: true))
}
#Preview("Loop outcome — no change yet") {
    EpisodeOutcomeView(state: .demo(changed: false))
}
#endif
