import SwiftUI

/// Shared chrome for every onboarding screen (`docs/ui-spec-v2.md` §5).
///
/// Lays out, top to bottom:
/// - a slim top bar: a 44pt back chevron (only when `state.canGoBack`) and the
///   segmented `OnboardingProgressBar` (only when the step is one of the six
///   substantive steps),
/// - a single left-aligned scroll region with `Space.s5` horizontal margins and
///   a decorative page-entrance (opacity + 12→0 offset) that respects Reduce
///   Motion via `pageEntrance(_:)`,
/// - the fixed `BottomCTABar`, supplied by the caller and pinned via
///   `safeAreaInset(edge: .bottom)` so content scrolls under it and the bar
///   rises above the keyboard on the baseline-entry step.
///
/// The caller passes its own configured `BottomCTABar` as `cta` (title, enabled,
/// loading, optional secondary), keeping every screen's single action in one
/// place. The outer column is intentionally NOT opted out of the keyboard safe
/// area, so field + CTA shrink and rise together when the number pad appears.
struct OnboardingScaffold<Content: View, CTA: View>: View {
    @Bindable private var state: OnboardingState
    private let content: () -> Content
    private let cta: () -> CTA
    @State private var appeared = false

    init(
        state: OnboardingState,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder cta: @escaping () -> CTA
    ) {
        self.state = state
        self.content = content
        self.cta = cta
    }

    var body: some View {
        ZStack {
            // Subtle dawn atmosphere across the whole flow so onboarding shares
            // the app's weather identity; gentle enough to keep form fields legible.
            AtmosphericBackground(.clear)

            VStack(spacing: 0) {
                header

                ScrollView {
                    content()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.s5)
                        .padding(.top, Space.s4)
                        .padding(.bottom, Space.s4)
                        .pageEntrance(appeared)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { cta() }
            }
        }
        .onAppear { appeared = true }
    }

    /// A fixed-height top bar keeps the content start position steady across
    /// steps whether or not the chevron/bar are present. On `badNews`/`goodNews`
    /// the bar shows (steps 4, 5) but the chevron does not — those reveals are
    /// one-way.
    private var header: some View {
        HStack(spacing: Space.s3) {
            if state.canGoBack {
                Button {
                    state.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(Typo.headline)
                        .foregroundStyle(Palette.inkPrimary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back")
            }

            if let index = state.step.progressIndex {
                OnboardingProgressBar(step: index, of: OnboardingStep.progressTotal)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(height: 44)
        .padding(.horizontal, Space.s5)
        .padding(.top, Space.s2)
    }
}

#Preview("Scaffold — back + progress, 320pt") {
    OnboardingScaffold(state: .preview(step: .baseline)) {
        VStack(alignment: .leading, spacing: Space.s5) {
            Text("When do you usually reach for it?")
                .font(Typo.displayXL)
                .foregroundStyle(Palette.inkPrimary)
        }
    } cta: {
        BottomCTABar(primaryTitle: "Continue") {}
    }
    .frame(width: 320)
}

#Preview("Scaffold — no chrome (arrive), 440pt") {
    OnboardingScaffold(state: .preview(step: .arrive)) {
        VStack(alignment: .leading, spacing: Space.s5) {
            Text("A calmer way to vape less.")
                .font(Typo.displayXL)
                .foregroundStyle(Palette.inkPrimary)
        }
    } cta: {
        BottomCTABar(primaryTitle: "Get started") {}
    }
    .frame(width: 440)
}
