import SwiftUI

/// Shared press/disabled/shadow interaction for Puffley buttons.
///
/// Internal implementation detail — not part of the frozen public API (see
/// `docs/phase-1-api-contract.md`). Reused across the files in this directory
/// so every button style shares identical press-scale, disabled, and shadow
/// behaviour per `docs/ui-spec.md` §5.
///
/// Explicitly does NOT implement Duolingo's darker "ledge" under the button
/// face — that treatment is rejected in the spec. Uses a soft ambient shadow
/// instead.
struct PuffleyButtonStyle: ButtonStyle {
    var height: CGFloat
    var radius: CGFloat = Radius.control
    var fill: Color? = nil
    var pressedFill: Color? = nil
    var borderColor: Color? = nil
    var borderWidth: CGFloat = 0
    var labelColor: Color
    var isEnabled: Bool = true
    var showShadow: Bool = true
    /// When true the label is replaced by a spinner and the surface holds its
    /// pressed-less resting look — the owning `View` also `.disabled()`s itself.
    var isLoading: Bool = false
    /// Set by the owning button from `@Environment(\.accessibilityReduceMotion)`
    /// so the press scale collapses to instant under Reduce Motion (§6).
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !isLoading
        return ZStack {
            configuration.label
                // Long CTAs ("I want to change that") must shrink and wrap at
                // accessibility sizes rather than truncate ("I want to ch…").
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .opacity(isLoading ? 0 : 1)
            if isLoading {
                // Qualify: the app defines its own `ProgressView` (Features/
                // Progress) which shadows SwiftUI's spinner in this module.
                SwiftUI.ProgressView()
                    .progressViewStyle(.circular)
                    .tint(labelColor)
            }
        }
        .font(Typo.buttonLabel)
        .foregroundStyle(labelColor)
        .frame(maxWidth: .infinity)
        // Fixed height at normal sizes; grows (never shrinks below `height`) so a
        // wrapped two-line label at accessibility sizes isn't clipped.
        .frame(minHeight: height)
        .background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill((pressed ? (pressedFill ?? fill) : fill) ?? .clear)
        )
        .overlay(
            borderColor.map { color in
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(color, lineWidth: borderWidth)
            }
        )
        // Restrained shadow to match the v2 card language (black 0.04).
        .shadow(
            color: showShadow ? Color.black.opacity(0.04) : .clear,
            radius: 12, x: 0, y: 4
        )
        .scaleEffect(reduceMotion ? 1 : (pressed ? 0.97 : 1))
        .opacity(isEnabled ? 1 : 0.38)
        .animation(reduceMotion ? nil : Motion.press, value: configuration.isPressed)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLoading ? [.updatesFrequently] : [])
    }
}

/// The screen's single primary call to action. Filled `primary`, `inkOnColor`
/// label, no border. Bottom-anchored, full width minus margins.
///
/// See `docs/ui-spec.md` §5, `docs/phase-1-api-contract.md` §A4.
public struct PrimaryButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let title: String
    private let isEnabled: Bool
    private let isLoading: Bool
    private let action: () -> Void

    /// `isLoading` swaps the label for a spinner and blocks taps (in-flight
    /// commit). Additive over the v1 signature — existing call sites compile
    /// unchanged.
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
                    fill: Palette.primary,
                    pressedFill: Palette.primaryPressed,
                    labelColor: Palette.inkOnColor,
                    isEnabled: isEnabled && !isLoading,
                    isLoading: isLoading,
                    reduceMotion: reduceMotion
                )
            )
            .disabled(!isEnabled || isLoading)
    }
}

#Preview("PrimaryButton — enabled") {
    PrimaryButton("Continue") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("PrimaryButton — disabled") {
    PrimaryButton("Continue", isEnabled: false) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("PrimaryButton — loading") {
    PrimaryButton("Continue", isLoading: true) {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("PrimaryButton — states") {
    VStack(spacing: Space.s4) {
        PrimaryButton("Continue") {}
        PrimaryButton("Continue", isEnabled: false) {}
        PrimaryButton("Continue", isLoading: true) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("PrimaryButton — accessibility5") {
    VStack(spacing: Space.s4) {
        PrimaryButton("Continue") {}
        PrimaryButton("Continue", isEnabled: false) {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility5)
}
