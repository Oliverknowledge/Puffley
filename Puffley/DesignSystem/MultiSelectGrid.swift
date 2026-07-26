import SwiftUI

/// Two-column multi-select grid of `SelectableCard`s — the usage-context and
/// motivation steps (`ui-spec-v2` §7, steps 3–4). Selection is a `Set`; tapping
/// toggles membership. Zero selections is valid (both steps are optional).
public struct MultiSelectGrid<Option: Hashable & Identifiable>: View {
    private let options: [Option]
    @Binding private var selection: Set<Option>
    private let title: (Option) -> String
    private let systemImage: (Option) -> String?

    public init(
        options: [Option],
        selection: Binding<Set<Option>>,
        title: @escaping (Option) -> String,
        systemImage: @escaping (Option) -> String?
    ) {
        self.options = options
        self._selection = selection
        self.title = title
        self.systemImage = systemImage
    }

    private let columns = [
        GridItem(.flexible(), spacing: Space.s3),
        GridItem(.flexible(), spacing: Space.s3),
    ]

    public var body: some View {
        LazyVGrid(columns: columns, spacing: Space.s3) {
            ForEach(options) { option in
                SelectableCard(
                    title: title(option),
                    systemImage: systemImage(option),
                    isSelected: selection.contains(option)
                ) {
                    if selection.contains(option) {
                        selection.remove(option)
                    } else {
                        selection.insert(option)
                    }
                }
            }
        }
    }
}

private struct ContextPreview: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let symbol: String
}

private struct MultiSelectGridPreview: View {
    private let options = [
        ContextPreview(title: "Mornings", symbol: "sunrise"),
        ContextPreview(title: "After meals", symbol: "fork.knife"),
        ContextPreview(title: "Work/study", symbol: "desktopcomputer"),
        ContextPreview(title: "Socialising", symbol: "person.2"),
        ContextPreview(title: "Boredom", symbol: "hourglass"),
        ContextPreview(title: "Stress", symbol: "bolt.heart"),
    ]
    @State private var selection: Set<ContextPreview> = []

    var body: some View {
        MultiSelectGrid(
            options: options,
            selection: $selection,
            title: \.title,
            systemImage: { $0.symbol }
        )
        .padding(Space.s5)
        .background(Palette.canvas)
    }
}

#Preview("MultiSelectGrid") {
    MultiSelectGridPreview()
}

#Preview("MultiSelectGrid — accessibility5") {
    ScrollView { MultiSelectGridPreview() }
        .dynamicTypeSize(.accessibility5)
        .background(Palette.canvas)
}
