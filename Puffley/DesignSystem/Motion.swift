import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Reusable motion tokens for the v2 redesign (`docs/ui-spec-v2.md` §6).
///
/// These are the single source of truth for animation curves and timings. Every
/// animated call site pairs a token with a read of
/// `@Environment(\.accessibilityReduceMotion)` and degrades to an **instant**
/// state change when Reduce Motion is on — no offset, no count-up, no stagger.
/// The `View` helpers below (`pressable()`, `pageEntrance(_:)`) already bake in
/// that check; hand-rolled call sites must do the same.
///
/// Design rules encoded here: calm springs, no bounce-heavy/childish motion, no
/// confetti, and motion never blocks input (entrances are decorative; CTAs are
/// tappable immediately).
public enum Motion {
    /// Press feedback — pairs with a **scale 0.97** (see `pressable()`).
    public static let press = Animation.spring(response: 0.25, dampingFraction: 0.7)
    /// Selection fills, toggles, checkmark reveals.
    public static let control = Animation.spring(response: 0.35, dampingFraction: 0.8)
    /// Segmented progress-indicator fill advance.
    public static let progress = Animation.spring(response: 0.4, dampingFraction: 0.9)
    /// Step appearance — pairs with **opacity 0→1 + offset +12→0** (see `pageEntrance(_:)`).
    public static let pageEntrance = Animation.easeOut(duration: 0.35)
    /// Opacity cross-fade between mascot states.
    public static let mascotCrossfade = Animation.easeInOut(duration: 0.4)
    /// Projection numerals count 0→value over this duration (Reduce Motion → jump).
    public static let countUpDuration: Double = 0.9
    /// Incremental per-child delay for staggered entrances (cap the index at 6).
    public static let staggerStep: Double = 0.04

    /// Convenience alias: selection cross-fades use the `control` curve.
    public static let selection = control

    /// The vertical offset a page-entrance element travels (+12 → 0).
    public static let pageEntranceOffset: CGFloat = 12
}

// MARK: - Haptics

/// The only two meaningful haptic moments in the redesign (`ui-spec-v2.md` §6):
/// a light tap on a meaningful **selection**, a medium tap on **commit**
/// (Continue / complete). Never fired on scroll or passive transitions.
public enum PuffleyHaptic {
    case selection
    case commit

    /// Fires the corresponding system feedback. Safe no-op off-device.
    public func perform() {
        #if canImport(UIKit)
        switch self {
        case .selection:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .commit:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        #endif
    }
}

// MARK: - View helpers

public extension View {
    /// Adds immediate press feedback — a **scale to 0.97** on touch-down with
    /// the `Motion.press` spring. Works on any view (gesture-based, so it
    /// composes with `Button(.plain)` or a bare tappable surface).
    ///
    /// Reduce Motion aware: when on, the scale is suppressed entirely (no
    /// squish) so pressing produces no motion. Does not consume the tap — the
    /// underlying button/gesture still fires.
    func pressable() -> some View {
        modifier(PressableModifier())
    }

    /// Applies the step-entrance treatment: **opacity 0→1 and a +12→0 vertical
    /// offset** as `isVisible` flips true, over `Motion.pageEntrance`.
    ///
    /// Reduce Motion aware: when on, the view is shown instantly at its final
    /// position with no offset and no animation. Purely decorative — it never
    /// gates interaction.
    func pageEntrance(_ isVisible: Bool) -> some View {
        modifier(PageEntranceModifier(isVisible: isVisible))
    }

    /// Fires a `PuffleyHaptic` when this view is tapped. A thin convenience for
    /// call sites that want commit/selection feedback on their own tappable
    /// surface; components in this module fire haptics internally already.
    func onboardingHaptic(_ kind: PuffleyHaptic) -> some View {
        simultaneousGesture(TapGesture().onEnded { kind.perform() })
    }
}

/// Gesture-driven press scale. A `DragGesture(minimumDistance: 0)` reports
/// touch-down/up without swallowing the tap (it runs *simultaneously* with the
/// host button), so any wrapped control keeps working.
private struct PressableModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressed = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(reduceMotion ? 1 : (isPressed ? 0.97 : 1))
            .animation(reduceMotion ? nil : Motion.press, value: isPressed)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !isPressed { isPressed = true } }
                    .onEnded { _ in isPressed = false }
            )
    }
}

/// Opacity + vertical-offset entrance, collapsed to an instant reveal under
/// Reduce Motion.
private struct PageEntranceModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isVisible: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: (reduceMotion || isVisible) ? 0 : Motion.pageEntranceOffset)
            .animation(reduceMotion ? nil : Motion.pageEntrance, value: isVisible)
    }
}
