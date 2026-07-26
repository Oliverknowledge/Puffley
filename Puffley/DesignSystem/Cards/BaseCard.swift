import SwiftUI

/// Shared card surface chrome: fill, radius, hairline border, soft shadow.
///
/// Internal implementation detail — not part of the frozen public API.
/// `BaseCard` and `StatTile` both render this identical visual treatment
/// (per `docs/ui-spec.md` §6, "Stat tile: Base, padding `space4`") but with
/// different padding, so the chrome lives here once rather than being
/// duplicated. `OptionRow` and `SpeechBubble` do not use this — the spec
/// does not give them a shadow.
struct CardChrome<Content: View>: View {
    var padding: CGFloat = Space.s5
    var borderWidth: CGFloat = 1
    var borderColor: Color = Palette.hairline
    var showShadow: Bool = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(Palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            )
            // v2 restrained shadow (ui-spec-v2 §4): black 0.04, radius 12, y 4.
            .shadow(color: showShadow ? Color.black.opacity(0.04) : .clear, radius: 12, x: 0, y: 4)
    }
}

/// The default card surface. `surface` fill, `radiusMD`, `space5` padding.
///
/// Uses **both** a 1px hairline border and a soft shadow — the border does
/// the work on the warm canvas where shadow alone disappears. Cards never
/// nest more than one level; never stack a shadowed card on a shadowed card.
///
/// See `docs/ui-spec.md` §6, `docs/phase-1-api-contract.md` §A5.
public struct BaseCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        CardChrome(padding: Space.s5) { content }
    }
}

#Preview("BaseCard") {
    BaseCard {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Card title")
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
            Text("Supporting copy that lives inside the default card surface.")
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
        }
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("BaseCard — multiple") {
    VStack(spacing: Space.s6) {
        BaseCard {
            Text("First card")
                .font(Typo.headline)
                .foregroundStyle(Palette.inkPrimary)
        }
        BaseCard {
            Text("Second card")
                .font(Typo.headline)
                .foregroundStyle(Palette.inkPrimary)
        }
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}
