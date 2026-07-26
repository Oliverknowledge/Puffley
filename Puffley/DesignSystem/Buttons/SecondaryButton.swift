import SwiftUI

/// Alternate action, e.g. "I'll set this later". `surface` fill, 1.5pt
/// `hairline` border, `primary` label.
///
/// See `docs/ui-spec.md` §5, `docs/phase-1-api-contract.md` §A4.
public struct SecondaryButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let title: String
    private let isEnabled: Bool
    private let isLoading: Bool
    private let action: () -> Void

    public init(_ title: String, isEnabled: Bool = true, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isEnabled = isEnabled
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(title, action: action)
            .buttonStyle(
                PuffleyButtonStyle(
                    height: 56,
                    fill: Palette.surface,
                    borderColor: Palette.hairline,
                    borderWidth: 1.5,
                    labelColor: Palette.primary,
                    isEnabled: isEnabled && !isLoading,
                    isLoading: isLoading,
                    reduceMotion: reduceMotion
                )
            )
            .disabled(!isEnabled || isLoading)
    }
}

#Preview("SecondaryButton — enabled") {
    SecondaryButton("I'll set this later") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("SecondaryButton — disabled") {
    SecondaryButton("I'll set this later", isEnabled: false) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("SecondaryButton — states") {
    VStack(spacing: Space.s4) {
        SecondaryButton("I'll set this later") {}
        SecondaryButton("I'll set this later", isEnabled: false) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
