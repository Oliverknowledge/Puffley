import SwiftUI

/// A small downward-pointing triangle, 10pt wide/tall — the speech bubble's
/// tail toward the mascot beneath it. Internal, single-use shape.
private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// `surface`, `Radius.chip`, 1.5pt `hairline`, padding `space4`, 10pt tail
/// toward the mascot. Max ~2 lines / ~70 characters — enforced by caller
/// copy discipline, not truncation, per `docs/ui-spec.md` §6.
///
/// Puffley's onboarding layout (§8.1) places the bubble above the mascot,
/// so the tail points downward toward it.
///
/// See `docs/phase-1-api-contract.md` §A5.
public struct SpeechBubble: View {
    private let text: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                // ~2 lines at normal sizes (caller copy discipline keeps it
                // short); at accessibility sizes the copy must wrap freely
                // rather than truncate, so the hard cap is lifted there.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .padding(Space.s4)
                .background(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .fill(Palette.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1.5)
                )
            BubbleTail()
                .fill(Palette.surface)
                .overlay(
                    BubbleTail()
                        .stroke(Palette.hairline, lineWidth: 1.5)
                )
                .frame(width: 20, height: 10)
                .offset(y: -1)
        }
    }
}

#Preview("SpeechBubble — short") {
    SpeechBubble("How did today go?")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("SpeechBubble — two lines") {
    SpeechBubble("Roughly how much do you vape now? A rough number is fine.")
        .padding(Space.s5)
        .background(Palette.canvas)
}
