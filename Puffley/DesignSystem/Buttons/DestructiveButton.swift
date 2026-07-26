import SwiftUI

/// Delete-all-data only. `surface` fill, 1.5pt `destructive` border,
/// `destructive` label. The single legitimate use of the destructive token.
///
/// See `docs/ui-spec.md` §5, `docs/phase-1-api-contract.md` §A4.
public struct DestructiveButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let title: String
    private let action: () -> Void

    public init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(title, action: action)
            .buttonStyle(
                PuffleyButtonStyle(
                    height: 56,
                    fill: Palette.surface,
                    borderColor: Palette.destructive,
                    borderWidth: 1.5,
                    labelColor: Palette.destructive,
                    reduceMotion: reduceMotion
                )
            )
    }
}

#Preview("DestructiveButton") {
    DestructiveButton("Delete all data") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}
