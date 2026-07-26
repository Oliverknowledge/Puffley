import SwiftUI

/// The undo affordance shown after a log. `TodayView` owns the 5-second
/// auto-dismiss timer and this component's visibility (gated on
/// `state.snapshot.canUndo`) — this view only renders the row and forwards
/// the tap.
///
/// Calm, matter-of-fact copy — logging is not an event worth celebrating or
/// apologising for.
///
/// See `docs/phase-3-api-contract.md` §A1.
struct TodayUndoPill: View {
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            Text("Logged.")
                .font(Typo.callout)
                .foregroundStyle(Palette.inkSecondary)
            Spacer(minLength: Space.s2)
            Button("Undo", action: onUndo)
                .font(Typo.buttonLabel)
                .foregroundStyle(Palette.primary)
                .pressable()
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Palette.surfaceSunken)
        )
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

#Preview("TodayUndoPill") {
    TodayUndoPill(onUndo: {})
        .padding(Space.s5)
        .background(Palette.canvas)
}
