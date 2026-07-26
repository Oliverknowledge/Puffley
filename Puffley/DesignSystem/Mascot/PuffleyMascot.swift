import SwiftUI

/// The Puffley cloud mascot.
///
/// This is the **only** place in the codebase that may reference a mascot
/// asset name (`MascotNeutral`, `MascotAttentive`, `MascotSettled`,
/// `MascotResting`). Callers select a state via `PuffleyMascotState`; the
/// asset name is derived internally.
///
/// The mascot is decorative — it never carries information that isn't
/// available elsewhere on screen — so it hides itself from accessibility
/// clients internally. Callers cannot forget this.
///
/// State changes cross-fade on the shared `Motion.mascotCrossfade` token. No
/// other animation (no bounce, no idle loop, no scale pulse, no rotation) is
/// applied here. Reduce-Motion-aware: the cross-fade collapses to an instant
/// swap when Reduce Motion is on.
public struct PuffleyMascot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let state: PuffleyMascotState
    private let size: CGFloat

    public init(_ state: PuffleyMascotState, size: CGFloat = 120) {
        self.state = state
        self.size = size
    }

    private var assetName: String {
        "Mascot" + state.rawValue.capitalized
    }

    public var body: some View {
        Image(assetName)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : Motion.mascotCrossfade, value: state)
            .accessibilityHidden(true)
    }
}

#Preview("All states") {
    HStack(spacing: 16) {
        ForEach(PuffleyMascotState.allCases, id: \.self) { state in
            PuffleyMascot(state)
        }
    }
    .padding()
}

#Preview("Size 72") {
    PuffleyMascot(.attentive, size: 72)
        .padding()
}

#Preview("Size 120") {
    PuffleyMascot(.resting, size: 120)
        .padding()
}
