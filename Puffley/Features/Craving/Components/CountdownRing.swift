import SwiftUI

/// The delay timer's countdown display — a large ring (`radiusFull` stroke,
/// 4pt `accent`) framing the remaining time in `heroNumeral`, monospaced so
/// digits don't jitter as they change.
///
/// Static geometry: the ring itself never animates. The only motion on the
/// timing screen is the mascot's breathing loop, applied by the caller
/// (`docs/ui-spec.md` §7) — a countdown-progress arc here would be a second,
/// competing animation.
struct CountdownRing: View {
    let formattedRemaining: String
    var diameter: CGFloat = 240

    var body: some View {
        Circle()
            .strokeBorder(Palette.accent, lineWidth: 4)
            .frame(width: diameter, height: diameter)
            .overlay(
                Text(formattedRemaining)
                    .heroNumeralFont()
                    .foregroundStyle(Palette.inkPrimary)
                    .padding(Space.s4)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(formattedRemaining) remaining")
    }
}

#Preview("CountdownRing") {
    CountdownRing(formattedRemaining: "04:00")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("CountdownRing — under a minute") {
    CountdownRing(formattedRemaining: "00:07")
        .padding(Space.s5)
        .background(Palette.canvas)
}
