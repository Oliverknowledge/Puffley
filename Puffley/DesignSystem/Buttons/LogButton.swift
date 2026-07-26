import SwiftUI

/// Distinguishes the two hero logging actions: `+1` (single, filled) and
/// `+5` (batch, tinted — always writes `isEstimate = true` in the caller).
///
/// See `docs/phase-1-api-contract.md` §A4.
public enum LogButtonKind {
    case increment
    case batch
}

/// The most important control in the app. 72pt tall hero log button.
///
/// `.increment` is filled `primary` with `inkOnColor` label (the `+1` path).
/// `.batch` is tinted `primaryTint` with a `primaryBright` border and
/// `primary` label (the `+5` path).
///
/// Corner radius: the v2 `Radius.control` intent token (20) — the shared
/// control radius for buttons and inputs. (This resolves the v1 spec's
/// self-contradiction, where §4 named "hero log buttons" under `radiusLG`
/// (20) while §5's preamble said "All buttons ... radiusMD"; the v2 scale
/// gives every button one intent token at the same 20pt geometry.)
///
/// See `docs/ui-spec-v2.md` §4, `docs/phase-1-api-contract.md` §A4.
public struct LogButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let kind: LogButtonKind
    private let title: String
    private let action: () -> Void

    public init(kind: LogButtonKind, title: String, action: @escaping () -> Void) {
        self.kind = kind
        self.title = title
        self.action = action
    }

    public var body: some View {
        // Every tap logs a puff — a definitional commit — so the commit haptic
        // lives here rather than at the call site (§6). Fired before the action
        // so feedback is immediate. (The generic `PrimaryButton` leaves commit
        // haptics to its call site, because its "commit-ness" is contextual;
        // `LogButton` always commits.)
        Button(title) {
            PuffleyHaptic.commit.perform()
            action()
        }
        .buttonStyle(style)
    }

    private var style: PuffleyButtonStyle {
        switch kind {
        case .increment:
            return PuffleyButtonStyle(
                height: 72,
                radius: Radius.control,
                fill: Palette.primary,
                pressedFill: Palette.primaryPressed,
                labelColor: Palette.inkOnColor,
                reduceMotion: reduceMotion
            )
        case .batch:
            return PuffleyButtonStyle(
                height: 72,
                radius: Radius.control,
                fill: Palette.primaryTint,
                borderColor: Palette.primaryBright,
                borderWidth: 1.5,
                labelColor: Palette.primary,
                reduceMotion: reduceMotion
            )
        }
    }
}

#Preview("LogButton — increment") {
    LogButton(kind: .increment, title: "+1") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("LogButton — batch") {
    LogButton(kind: .batch, title: "+5") {}
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("LogButton — side by side") {
    HStack(spacing: Space.s4) {
        LogButton(kind: .increment, title: "+1") {}
        LogButton(kind: .batch, title: "+5") {}
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
