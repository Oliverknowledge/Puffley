import SwiftUI

/// The route to free NHS stop-smoking support, as one compact row at the foot of
/// Learn.
///
/// This was `GoalOutcomeCard`, which also carried a goal-framed outcome headline
/// ("about 42% fewer than when you started") and its self-reported caption. The
/// Recovery Passport now states the same thing better — a weekly average against
/// the starting number, rather than today's spot count, which reads 0 at 8am — so
/// keeping both put the same fact on screen twice in two different framings, which
/// is the habit that gave this app six names for one number.
///
/// What did NOT move to the Passport is this signpost. The Passport is deliberately
/// standalone and refers to no third party, so the route to real human support has
/// to live somewhere: here.
struct CessationSupportSignpost: View {
    var onOpenSupport: () -> Void

    var body: some View {
        Button(action: onOpenSupport) {
            HStack(spacing: Space.s3) {
                Image(systemName: "cross.case")
                    .font(Typo.headline)
                    .foregroundStyle(Palette.primary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Free NHS help to quit")
                        .font(Typo.headline)
                        .foregroundStyle(Palette.primary)
                    Text("Local stop-smoking services, at no cost.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.s2)
                Image(systemName: "chevron.right")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.primary)
                    .accessibilityHidden(true)
            }
            .padding(Space.s5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.primaryTint))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Free NHS help to quit. Local stop-smoking services, at no cost.")
        .accessibilityAddTraits(.isLink)
    }
}

#if DEBUG
#Preview("Cessation signpost") {
    CessationSupportSignpost(onOpenSupport: {})
        .padding()
        .background(Palette.canvas)
}
#endif
