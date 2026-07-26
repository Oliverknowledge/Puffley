import SwiftUI

/// Single-select stack of `SelectableCard`s — the pace selector (`ui-spec-v2`
/// §7, step 7). Each option renders a title + explanatory subtitle; tapping one
/// updates the `selection` binding. Exactly one is always selected.
public struct SegmentedCardGroup<Option: Hashable>: View {
    private let options: [Option]
    @Binding private var selection: Option
    private let title: (Option) -> String
    private let subtitle: (Option) -> String

    public init(
        options: [Option],
        selection: Binding<Option>,
        title: @escaping (Option) -> String,
        subtitle: @escaping (Option) -> String
    ) {
        self.options = options
        self._selection = selection
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(spacing: Space.s3) {
            ForEach(options, id: \.self) { option in
                SelectableCard(
                    title: title(option),
                    subtitle: subtitle(option),
                    isSelected: selection == option
                ) {
                    selection = option
                }
            }
        }
    }
}

private enum PacePreview: String, CaseIterable, Hashable {
    case gentle, steady, faster
    var title: String { rawValue.capitalized }
    var subtitle: String {
        switch self {
        case .gentle: return "About 5% fewer each week."
        case .steady: return "About 10% fewer each week."
        case .faster: return "About 15% fewer each week."
        }
    }
}

private struct SegmentedCardGroupPreview: View {
    @State private var pace: PacePreview = .steady
    var body: some View {
        SegmentedCardGroup(
            options: PacePreview.allCases,
            selection: $pace,
            title: \.title,
            subtitle: \.subtitle
        )
        .padding(Space.s5)
        .background(Palette.canvas)
    }
}

#Preview("SegmentedCardGroup") {
    SegmentedCardGroupPreview()
}

#Preview("SegmentedCardGroup — accessibility5") {
    SegmentedCardGroupPreview()
        .dynamicTypeSize(.accessibility5)
}
