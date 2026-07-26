import SwiftUI

/// The consent disclosure shown on the first "Prepare with Claude" tap
/// (claude-planner-api-contract §7). States plainly which summarised facts are
/// sent, that raw history and exact timestamps are NOT sent, that the on-device
/// engine found the pattern and Claude only words it, and that nothing activates
/// without approval. Explicit accept required; declining sends nothing.
///
/// Non-punitive design system throughout — `primary`/`accent` only, calm copy,
/// Dynamic Type / Reduce Motion / VoiceOver friendly.
public struct PrepareWithClaudeDisclosureSheet: View {
    private let onAllow: () -> Void
    private let onDecline: () -> Void

    /// - Parameters:
    ///   - onAllow: wired to `ClaudePlannerState.grantConsent()`.
    ///   - onDecline: wired to `ClaudePlannerState.declineConsent()` and dismissal.
    public init(onAllow: @escaping () -> Void, onDecline: @escaping () -> Void) {
        self.onAllow = onAllow
        self.onDecline = onDecline
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s6) {
                header
                sentCard
                notSentCard
                footnote
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.s5)
            .padding(.top, Space.s6)
            .padding(.bottom, Space.s7)
        }
        .background(Palette.canvas)
        .safeAreaInset(edge: .bottom) { actions }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Label {
                Text("Prepare with Claude")
                    .font(Typo.title1)
                    .foregroundStyle(Palette.inkPrimary)
            } icon: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Palette.accent)
            }
            Text("Puffley can ask Claude to put your logged pattern into words and draft a plan you can adjust. Here's exactly what that involves.")
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sentCard: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                cardTitle("What gets sent", systemImage: "arrow.up.forward")
                bullet("A short summary of your risk window — the time of day and how many moments you logged there.")
                bullet("Counts and day totals your device already worked out.")
                bullet("The delay lengths and coping actions Puffley offers, so Claude can pick from them.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var notSentCard: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                cardTitle("What never leaves your device", systemImage: "lock")
                bullet("Your raw history and the exact time of any single moment.")
                bullet("Your name or anything that identifies you.")
                bullet("Any other health data.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footnote: some View {
        Text("Your device found the pattern on its own — Claude only helps word it and draft a plan. Nothing starts automatically: a delay only ever begins when you tap to start it.")
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        VStack(spacing: Space.s3) {
            PrimaryButton("Allow") {
                PuffleyHaptic.commit.perform()
                onAllow()
            }
            TertiaryButton("Not now") { onDecline() }
        }
        .padding(.horizontal, Space.s5)
        .padding(.top, Space.s3)
        .padding(.bottom, Space.s4)
        .background(.ultraThinMaterial)
    }

    private func cardTitle(_ text: String, systemImage: String) -> some View {
        Label {
            Text(text)
                .font(Typo.headline)
                .foregroundStyle(Palette.inkPrimary)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.primary)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Image(systemName: "circle.fill")
                .font(.system(size: 5))
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.callout)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#if DEBUG
#Preview("Disclosure") {
    Color.clear.sheet(isPresented: .constant(true)) {
        PrepareWithClaudeDisclosureSheet(onAllow: {}, onDecline: {})
    }
}

#Preview("Disclosure — XXL") {
    PrepareWithClaudeDisclosureSheet(onAllow: {}, onDecline: {})
        .dynamicTypeSize(.accessibility2)
}
#endif
