import SwiftUI

/// Base card chrome with `space4` padding. `subhead` label → `title1`
/// value → `footnote` context. Optional delta pill (`caption`, `radiusXS`,
/// `primaryTint`).
///
/// See `docs/ui-spec.md` §6, `docs/phase-1-api-contract.md` §A5.
public struct StatTile: View {
    private let label: String
    private let value: String
    private let context: String?
    private let delta: String?

    public init(label: String, value: String, context: String? = nil, delta: String? = nil) {
        self.label = label
        self.value = value
        self.context = context
        self.delta = delta
    }

    public var body: some View {
        CardChrome(padding: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(label)
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                    Spacer()
                    if let delta {
                        Text(delta)
                            .font(Typo.caption)
                            .foregroundStyle(Palette.inkPrimary)
                            .padding(.horizontal, Space.s2)
                            .padding(.vertical, Space.s1)
                            .background(
                                RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                                    .fill(Palette.primaryTint)
                            )
                    }
                }
                Text(value)
                    .font(Typo.title1)
                    .foregroundStyle(Palette.inkPrimary)
                    .monospacedDigit()
                if let context {
                    Text(context)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
        }
    }
}

#Preview("StatTile — full") {
    StatTile(label: "Today", value: "12", context: "of 15 target", delta: "-18%")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("StatTile — no delta") {
    StatTile(label: "Today", value: "12", context: "of 15 target")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("StatTile — minimal") {
    StatTile(label: "Cravings delayed", value: "4")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("StatTile — side by side") {
    HStack(spacing: Space.s4) {
        StatTile(label: "Today", value: "~12", context: "of 15 target")
        StatTile(label: "Avg gap", value: "2h 10m", delta: "+12%")
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
