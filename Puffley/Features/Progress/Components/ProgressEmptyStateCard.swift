import SwiftUI

/// The calm empty state shown in place of the chart when
/// `report.hasEnoughForChart == false` (empty scenario, or fewer than 2
/// logged days) — `docs/ui-spec.md` §6 "Empty state: no border, no shadow,
/// `inkTertiary` centred copy. Absence should feel like space, not a broken
/// component." and rule 7, "<2 days of data -> empty state, not a
/// degenerate one-point line."
///
/// Sized to roughly match the chart card's footprint so the screen doesn't
/// visibly jump in height between the empty and populated states.
struct ProgressEmptyStateCard: View {
    var body: some View {
        VStack(spacing: Space.s4) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)

            Text("Your trend shows up here after a couple of days of logging.")
                .font(Typo.body)
                .foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 260)
    }
}

#Preview("ProgressEmptyStateCard") {
    ProgressEmptyStateCard()
        .padding(Space.s5)
        .background(Palette.canvas)
}
