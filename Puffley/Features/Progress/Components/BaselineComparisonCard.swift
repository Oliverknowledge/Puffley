import SwiftUI

/// "About N% below your starting point" — `docs/ui-spec.md` §8.6,
/// `docs/phase-5-api-contract.md` "Agent A", baseline comparison card row.
struct BaselineComparisonCard: View {
    let baseline: BaselineComparison

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s2) {
                Label {
                    Text("Compared to your starting point")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    // Neutral marker for "where you started" — no valence, no
                    // alarm colour (`docs/ui-spec-v2.md` §2).
                    Image(systemName: "flag")
                        .foregroundStyle(Palette.inkTertiary)
                }
                .font(Typo.subhead)

                if let percentBelow = baseline.percentBelow {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                        Text(BaselineComparisonCopy.headline(forPercentBelow: percentBelow))
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                        EstimateBadge(isEstimate: baseline.isEstimate)
                    }
                } else {
                    Text("Not enough recent data yet")
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }
}

#Preview("BaselineComparisonCard — below") {
    BaselineComparisonCard(baseline: BaselineComparison(baseline: 20, recentAverage: 14, percentBelow: 30, isEstimate: false))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("BaselineComparisonCard — above, estimated") {
    BaselineComparisonCard(baseline: BaselineComparison(baseline: 20, recentAverage: 24, percentBelow: -20, isEstimate: true))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("BaselineComparisonCard — insufficient data") {
    BaselineComparisonCard(baseline: BaselineComparison(baseline: 20, recentAverage: 0, percentBelow: nil, isEstimate: false))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("BaselineComparisonCard — extreme increase, multiplier wording") {
    BaselineComparisonCard(baseline: BaselineComparison(baseline: 20, recentAverage: 183, percentBelow: -815, isEstimate: true))
        .padding(Space.s5)
        .background(Palette.canvas)
}
