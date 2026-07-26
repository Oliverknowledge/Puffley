import SwiftUI

/// The Learn tab's hero: how many of the logged days came in on plan, and what that
/// looks like against last week.
///
/// **"On plan" is a count, not a verdict.** It is `isUnderTarget` — a day that was
/// logged and came in at or under the number the taper asked for that day. Days with
/// nothing logged are excluded from both halves of the fraction rather than counted as
/// failures: a day Puffley knows nothing about is not a bad day.
///
/// **No streak.** The obvious version of this card has a "best run / current run"
/// column, and `docs/ui-spec.md` rejects it by name — it violates the no-streaks
/// constraint, and "current run: 0 days" is the app telling someone who had one hard
/// evening that they are back to nothing. The right-hand column carries this week's
/// change instead, which is the same encouragement without the reset.
struct OnPlanHeroCard: View {
    let report: ProgressReport
    /// The clinician's target, when a plan carries one. Shown under the change because
    /// it is the number the person and their clinician actually agreed on.
    var clinicianTarget: Int?
    var clinician: String?

    private var loggedDays: [ProgressDay] { report.days.filter(\.hasAnyEntries) }
    private var onPlanDays: Int { loggedDays.filter(\.isUnderTarget).count }
    private var totalDays: Int { loggedDays.count }

    /// `nil` until there is something to be a fraction *of*. A "0 of 0 days" hero would
    /// be a headline about nothing.
    private var fraction: Double? {
        guard totalDays > 0 else { return nil }
        return Double(onPlanDays) / Double(totalDays)
    }

    var body: some View {
        BaseCard {
            HStack(alignment: .top, spacing: Space.s5) {
                onPlanColumn
                Divider()
                    .overlay(Palette.hairline)
                    .frame(maxHeight: 140)
                contextColumn
                    .frame(maxWidth: 130, alignment: .leading)
            }
        }
    }

    // MARK: - Left: days on plan

    @ViewBuilder private var onPlanColumn: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.onPlanLabel)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)

            if let fraction {
                Text(Copy.onPlanValue(onPlanDays, of: totalDays))
                    .font(Typo.title1)
                    .foregroundStyle(Palette.inkPrimary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)

                ProgressBar(fraction: fraction)

                Text(Copy.onPlanCaption(onPlanDays, of: totalDays))
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(Copy.onPlanEmpty)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Right: this week, and the clinician's number

    @ViewBuilder private var contextColumn: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(Copy.thisWeekLabel)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                Text(Copy.weeklyValue(report.weeklyChange))
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = Copy.weeklyDetail(report.weeklyChange) {
                    Text(detail)
                        .font(Typo.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)

            if let clinicianTarget, let clinician {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(Copy.targetLabel(clinician: clinician))
                        .font(Typo.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .textCase(.uppercase)
                        .kerning(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Copy.targetValue(clinicianTarget))
                        .font(Typo.bodyEmphasis)
                        .foregroundStyle(Palette.inkPrimary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    enum Copy {
        static let onPlanLabel = "You're on plan"
        static let onPlanEmpty = "Log a few days and Puffley will show how many came in on plan."
        static let thisWeekLabel = "This week"

        static func onPlanValue(_ onPlan: Int, of total: Int) -> String {
            "\(onPlan) of \(total) \(total == 1 ? "day" : "days")"
        }

        /// Names what the remainder was, without a word for it. "The last two, no" is
        /// the mockup's line and it is the right register: factual, unbothered, no
        /// "missed" or "failed" anywhere.
        static func onPlanCaption(_ onPlan: Int, of total: Int) -> String {
            let over = total - onPlan
            guard over > 0 else { return "Every day you logged." }
            return "\(over) \(over == 1 ? "day was" : "days were") over."
        }

        static func weeklyValue(_ change: WeeklyChange) -> String {
            switch change {
            case .notEnoughHistory, .noPriorData: return "First week"
            case .change(let percent, _):
                if percent == 0 { return "About the same" }
                return "\(abs(percent))% \(percent > 0 ? "fewer" : "more")"
            }
        }

        static func weeklyDetail(_ change: WeeklyChange) -> String? {
            switch change {
            case .notEnoughHistory: return "Not enough history to compare yet."
            case .noPriorData:      return "Nothing logged last week."
            case .change(_, let isEstimate):
                return isEstimate ? "Than last week — includes estimates." : "Than last week."
            }
        }

        static func targetLabel(clinician: String) -> String { "\(clinician)'s target" }

        static func targetValue(_ target: Int) -> String {
            target == 0 ? "None a day" : "\(target) a day"
        }
    }
}

/// A plain proportion bar. Not a gauge, not a ring, no percentage shouted at the user —
/// the fraction above it already says the number, and this only makes it glanceable.
private struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.surfaceSunken)
                Capsule()
                    .fill(Palette.primary)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("On plan — with a clinician target") {
    OnPlanHeroCard(report: ProgressState.preview(.improving).report,
                   clinicianTarget: 5, clinician: "Dr Chen")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("On plan — standalone") {
    OnPlanHeroCard(report: ProgressState.preview(.normal).report)
        .padding(Space.s5)
        .background(Palette.canvas)
}
#endif
