import SwiftUI

/// The single render site for the estimate ("`~`" / hollow) treatment.
///
/// Renders nothing when `isEstimate == false`. When `true`, renders a small
/// hollow (stroke-only, no fill) pill carrying the `~` glyph — the shape
/// itself is "hollow" to echo the chart's hollow point markers, so the
/// distinction never relies on colour alone (`docs/ui-spec.md` §1,
/// "Data-honesty treatment").
///
/// See `docs/phase-1-api-contract.md` §A6.
public struct EstimateBadge: View {
    private let isEstimate: Bool

    public init(isEstimate: Bool) {
        self.isEstimate = isEstimate
    }

    public var body: some View {
        if isEstimate {
            Text("~ estimated")
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .padding(.horizontal, Space.s2)
                .padding(.vertical, Space.s1)
                .background(
                    RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                        .strokeBorder(Palette.inkTertiary, lineWidth: 1)
                )
        }
    }
}

#Preview("EstimateBadge — true") {
    EstimateBadge(isEstimate: true)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("EstimateBadge — false (renders nothing)") {
    VStack {
        Text("Nothing should render below:")
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkTertiary)
        EstimateBadge(isEstimate: false)
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("EstimateBadge — inline with value") {
    HStack(spacing: Space.s2) {
        Text("about 18% fewer")
            .font(Typo.title1)
            .foregroundStyle(Palette.inkPrimary)
        EstimateBadge(isEstimate: true)
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
