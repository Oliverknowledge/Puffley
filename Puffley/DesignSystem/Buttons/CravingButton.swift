import SwiftUI

/// Craving/delay entry point — a channel deliberately distinct from
/// consumption logging. `accentTint` fill, 1.5pt `accent` border.
///
/// *(Phase 1 integration: the label colour was originally a private hex
/// constant here, because `ui-spec.md` §5 gave a literal `#8A4A1F` with no
/// matching token. It is now `Palette.accentInk`, restoring §1's rule that
/// feature code references semantic names, never hex.)*
///
/// See `docs/ui-spec.md` §5, `docs/phase-1-api-contract.md` §A4.
public struct CravingButton: View {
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
                    fill: Palette.accentTint,
                    borderColor: Palette.accent,
                    borderWidth: 1.5,
                    labelColor: Palette.accentInk,
                    reduceMotion: reduceMotion
                )
            )
    }
}

#Preview("CravingButton") {
    CravingButton("I'm having a craving") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}
