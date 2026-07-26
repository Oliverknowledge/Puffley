import SwiftUI

/// Keeps the craving screens' full-bleed, `Spacer`-centered layout at normal
/// text sizes and makes them scrollable only at accessibility sizes — the
/// accessibility safety net for the three craving screens, which have no
/// scrolling of their own.
///
/// At every non-accessibility size (including the largest standard size,
/// `.xxxLarge`) the content is rendered directly, so the layout — and its
/// measured natural height — is exactly the centered, non-scrolling `VStack`
/// the craving overflow regression tests assert fits SE/17 Pro without
/// scrolling. At accessibility sizes the content grows past the viewport, so it
/// is wrapped in a `ScrollView` and the bottom CTA (`It passed` / `I vaped` /
/// `I'm done waiting`) stays reachable rather than clipped (`docs/ui-spec.md`
/// §2: above XXL, stacked layouts may reflow but must not clip).
struct FittingScrollView<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView { content() }
        } else {
            content()
        }
    }
}
