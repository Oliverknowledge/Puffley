import SwiftUI

/// The Puffley cloud drawn at a `PuffleyLoadStage` — the Today screen's
/// "how heavy is today" cloud.
///
/// This is a sibling of `PuffleyMascot`, not a replacement. `PuffleyMascot`
/// draws the four *expression* states and is used everywhere else;
/// this draws the six *load* stages and is used on Today only.
///
/// Like `PuffleyMascot`, this is the only place that may name a load asset
/// (`MascotLoad0`…`MascotLoad5`) — callers pass a stage and the asset name is
/// derived internally — and it hides itself from accessibility clients so no
/// caller can forget to. The cloud is decorative: everything it says, the hero
/// numeral beside it already says in words.
///
/// **Fixed frame, growing artwork.** All six imagesets share one canvas size
/// and one baseline, with the cloud drawn larger inside it at each stage. So
/// the view's frame never changes and the layout below it never reflows — the
/// growth is entirely in the art. That is also what lets the stage change be a
/// clean opacity cross-fade with nothing sliding underneath it.
///
/// Reduce-Motion-aware: the cross-fade collapses to an instant swap.
public struct PuffleyLoadMascot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let stage: PuffleyLoadStage
    private let width: CGFloat

    /// The aspect ratio the six imagesets are generated at (600×375 @3x).
    /// Fixing it here — rather than letting the image drive layout — keeps the
    /// frame identical across stages.
    private static let aspect: CGFloat = 600.0 / 375.0

    public init(_ stage: PuffleyLoadStage, width: CGFloat = 220) {
        self.stage = stage
        self.width = width
    }

    private var assetName: String { "MascotLoad\(stage.rawValue)" }

    public var body: some View {
        Image(assetName)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: width, height: width / Self.aspect)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : Motion.mascotCrossfade, value: stage)
            .accessibilityHidden(true)
    }
}

#Preview("All load stages") {
    VStack(spacing: 0) {
        ForEach(PuffleyLoadStage.allCases, id: \.self) { stage in
            PuffleyLoadMascot(stage, width: 200)
        }
    }
    .padding()
    .background(Palette.canvas)
}

#Preview("Stage ramp — side by side") {
    HStack(spacing: 0) {
        ForEach(PuffleyLoadStage.allCases, id: \.self) { stage in
            PuffleyLoadMascot(stage, width: 110)
        }
    }
    .padding()
    .background(Palette.canvas)
}
