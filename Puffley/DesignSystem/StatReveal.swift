import SwiftUI

/// A single projection line on a card surface (`ui-spec-v2` §7, step 8): a
/// `subhead` label, a count-up `ProjectionNumber`, and an optional `footnote`.
/// Used as the plan-reveal trio (starting point / first target / projected in 4
/// weeks). The count-up and its Reduce-Motion behaviour come from
/// `ProjectionNumber`.
public struct StatReveal: View {
    private let label: String
    private let value: Int
    private let unit: String?
    private let footnote: String?
    private let approximate: Bool

    public init(
        label: String,
        value: Int,
        unit: String? = nil,
        footnote: String? = nil,
        approximate: Bool = true
    ) {
        self.label = label
        self.value = value
        self.unit = unit
        self.footnote = footnote
        self.approximate = approximate
    }

    public var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(label)
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)
                ProjectionNumber(value: value, approximate: approximate, unit: unit)
                if let footnote {
                    Text(footnote)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview("StatReveal — trio") {
    VStack(spacing: Space.s4) {
        StatReveal(label: "Starting point", value: 60, unit: "a day", approximate: false)
        StatReveal(label: "Tomorrow's target", value: 54, unit: "a day", footnote: "Six fewer than today.")
        StatReveal(label: "Projected in 4 weeks", value: 39, unit: "a day", footnote: "If you keep to a steady pace.")
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("StatReveal — accessibility5") {
    StatReveal(label: "Projected in 4 weeks", value: 39, unit: "a day", footnote: "If you keep to a steady pace.")
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility5)
}
