import SwiftUI

/// The left-aligned editorial heading shared by every onboarding step
/// (`docs/ui-spec-v2.md` §3, §5): a `displayXL` title over an optional
/// `bodyEmphasis` lead line, both high-contrast on canvas. Keeps every screen
/// to the same two type sizes and the same left-aligned rhythm so onboarding
/// never reads as a component gallery.
struct OnboardingHeading: View {
    private let title: String
    private let lead: String?

    init(_ title: String, lead: String? = nil) {
        self.title = title
        self.lead = lead
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(title)
                .font(Typo.displayXL)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let lead {
                Text(lead)
                    .font(Typo.bodyEmphasis)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("OnboardingHeading") {
    OnboardingHeading(
        "How much do you vape now?",
        lead: "A rough number is fine — you can change this later."
    )
    .padding(Space.s5)
    .background(Palette.canvas)
}
