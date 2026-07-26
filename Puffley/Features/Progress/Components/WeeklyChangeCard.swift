import SwiftUI

/// "About N% fewer than last week" — `docs/ui-spec.md` §8.6,
/// `docs/phase-5-api-contract.md` "Agent A", weekly change card row.
///
/// Switches exhaustively on `WeeklyChange` (rule 3): the zero-denominator and
/// <7-day states render calm copy, never `inf`/`NaN`/a bare number.
struct WeeklyChangeCard: View {
    let change: WeeklyChange

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s2) {
                Label {
                    Text("Weekly change")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                } icon: {
                    // Valence-neutral icon (never a directional up/down arrow):
                    // a change card must not colour or glyph its own good/bad
                    // (`docs/ui-spec-v2.md` §2 — no red/orange in any outcome).
                    Image(systemName: "calendar")
                        .foregroundStyle(Palette.inkTertiary)
                }
                .font(Typo.subhead)

                switch change {
                case let .change(percent, isEstimate):
                    HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                        Text(headline(for: percent))
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                        EstimateBadge(isEstimate: isEstimate)
                    }
                    Text("than last week")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)

                case .notEnoughHistory:
                    Text("Not enough history yet")
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkSecondary)

                case .noPriorData:
                    Text("No puffs logged last week")
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }

    /// Negative `percent` = fewer than last week. Zero is called out
    /// separately so the card never reads the slightly odd "about 0% more".
    private func headline(for percent: Int) -> String {
        if percent == 0 { return "About the same" }
        return "about \(abs(percent))% \(percent < 0 ? "fewer" : "more")"
    }
}

#Preview("WeeklyChangeCard — fewer") {
    WeeklyChangeCard(change: .change(percent: -18, isEstimate: false))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("WeeklyChangeCard — more, estimated") {
    WeeklyChangeCard(change: .change(percent: 9, isEstimate: true))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("WeeklyChangeCard — same") {
    WeeklyChangeCard(change: .change(percent: 0, isEstimate: false))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("WeeklyChangeCard — not enough history") {
    WeeklyChangeCard(change: .notEnoughHistory)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("WeeklyChangeCard — no prior data") {
    WeeklyChangeCard(change: .noPriorData)
        .padding(Space.s5)
        .background(Palette.canvas)
}
