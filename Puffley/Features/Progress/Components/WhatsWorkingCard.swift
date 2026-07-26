import SwiftUI

/// The one filled card on Learn: what the person actually did that worked.
///
/// Every other card on this screen reports a number. This one reports an **action they
/// took** — cravings that passed after they chose to wait — which is the only thing on
/// the page that is a result of a decision rather than a measurement. That is why it
/// gets the ink: it is the part worth noticing.
///
/// **Filled, not celebratory.** No exclamation, no confetti, no "well done". `ui-spec`
/// bans fake celebration, and the restraint is the point — the fact is impressive
/// enough stated plainly.
///
/// **Absent at zero**, rather than shown empty. "0 cravings passed" on a filled card
/// would be the most prominent thing on the screen telling someone they have nothing to
/// show. `CravingsDelayedCard` already carries the neutral empty state.
struct WhatsWorkingCard: View {
    let metrics: CravingWeekMetrics

    var body: some View {
        HStack(alignment: .top, spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(Copy.eyebrow)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkOnColor.opacity(0.7))
                    .textCase(.uppercase)
                    .kerning(0.8)

                Text(Copy.headline(metrics.cravingsDelayed))
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkOnColor)
                    .fixedSize(horizontal: false, vertical: true)

                Text(Copy.detail(minutes: metrics.minutesOfSpace))
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkOnColor.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "sun.horizon")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Palette.inkOnColor.opacity(0.45))
                .accessibilityHidden(true)
        }
        .padding(Space.s5)
        .background(Palette.primary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    enum Copy {
        static let eyebrow = "The part that's working"

        static func headline(_ passed: Int) -> String {
            "\(passed) \(passed == 1 ? "craving" : "cravings") passed after a delay"
        }

        /// Minutes of space, framed as something they *created* — the delay is the
        /// thing they did, and the minutes are its size. Never "saved" or "avoided",
        /// which would claim a counterfactual nobody can know.
        static func detail(minutes: Int) -> String {
            "You created \(minutes) \(minutes == 1 ? "minute" : "minutes") of space this week."
        }
    }
}

#if DEBUG
#Preview("What's working") {
    WhatsWorkingCard(metrics: CravingWeekMetrics(cravingsDelayed: 6, minutesOfSpace: 20))
        .padding(Space.s5)
        .background(Palette.canvas)
}
#endif
