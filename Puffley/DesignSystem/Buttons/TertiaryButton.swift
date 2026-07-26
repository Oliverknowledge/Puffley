import SwiftUI

/// Inline, low-emphasis action. No fill, no border, `primary` label, 44pt
/// height (minimum tap target).
///
/// See `docs/ui-spec.md` §5, `docs/phase-1-api-contract.md` §A4.
public struct TertiaryButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let title: String
    private let isEnabled: Bool
    private let action: () -> Void

    public init(_ title: String, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        Button(title, action: action)
            .buttonStyle(
                PuffleyButtonStyle(
                    height: 44,
                    labelColor: Palette.primary,
                    isEnabled: isEnabled,
                    showShadow: false,
                    reduceMotion: reduceMotion
                )
            )
            .disabled(!isEnabled)
    }
}

#Preview("TertiaryButton — enabled") {
    TertiaryButton("How this works") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("TertiaryButton — disabled") {
    TertiaryButton("How this works", isEnabled: false) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("TertiaryButton — states") {
    VStack(spacing: Space.s4) {
        TertiaryButton("How this works") {}
        TertiaryButton("How this works", isEnabled: false) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
