import SwiftUI

/// Pinned bottom action area (`docs/ui-spec-v2.md` §5). Holds the single
/// full-width primary action and, when relevant, a secondary control beneath.
/// Sits on a `canvas` background with a top hairline and a subtle upward
/// `scrim` fade so scrolling content dissolves under it rather than hitting a
/// hard bar edge.
///
/// **Placement:** attach via `.safeAreaInset(edge: .bottom) { BottomCTABar(...) }`
/// so the scroll region insets correctly and the bar hugs the home indicator.
/// The primary button surfaces `isLoading` (in-flight commit) and `isEnabled`.
public struct BottomCTABar<Secondary: View>: View {
    private let primaryTitle: String
    private let isEnabled: Bool
    private let isLoading: Bool
    private let primaryAction: () -> Void
    private let secondary: Secondary

    public init(
        primaryTitle: String,
        isEnabled: Bool = true,
        isLoading: Bool = false,
        primaryAction: @escaping () -> Void,
        @ViewBuilder secondary: () -> Secondary = { EmptyView() }
    ) {
        self.primaryTitle = primaryTitle
        self.isEnabled = isEnabled
        self.isLoading = isLoading
        self.primaryAction = primaryAction
        self.secondary = secondary()
    }

    public var body: some View {
        VStack(spacing: Space.s2) {
            PrimaryButton(primaryTitle, isEnabled: isEnabled, isLoading: isLoading, action: primaryAction)
            secondary
        }
        .padding(.horizontal, Space.s5)
        .padding(.top, Space.s4)
        .padding(.bottom, Space.s2)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                Palette.canvas
                // Top hairline + a short upward fade so content melts under
                // the bar instead of meeting a hard edge (§5).
                Rectangle()
                    .fill(Palette.hairline)
                    .frame(height: 1)
            }
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Palette.scrim, .clear],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .frame(height: Space.s4)
                .offset(y: -Space.s4)
                .allowsHitTesting(false)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

private struct BottomCTABarHostPreview: View {
    var showSecondary: Bool = false
    var isLoading: Bool = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                ForEach(0..<12, id: \.self) { i in
                    Text("Scrolling content line \(i)")
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Space.s5)
        }
        .background(Palette.canvas)
        .safeAreaInset(edge: .bottom) {
            BottomCTABar(primaryTitle: "Continue", isLoading: isLoading) {} secondary: {
                if showSecondary {
                    TertiaryButton("Maybe later") {}
                }
            }
        }
    }
}

#Preview("BottomCTABar — primary only") {
    BottomCTABarHostPreview()
}

#Preview("BottomCTABar — with secondary") {
    BottomCTABarHostPreview(showSecondary: true)
}

#Preview("BottomCTABar — loading") {
    BottomCTABarHostPreview(isLoading: true)
}

#Preview("BottomCTABar — accessibility5") {
    BottomCTABarHostPreview(showSecondary: true)
        .dynamicTypeSize(.accessibility5)
}
