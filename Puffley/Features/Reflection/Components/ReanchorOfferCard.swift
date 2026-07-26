import SwiftUI

/// The consent-gated behavioural re-anchor offer (`ReflectionState.reanchorOffer`).
///
/// A calm, non-modal `BaseCard` — merely showing it changes nothing in the
/// plan; only tapping "Reset pace" does (`ReflectionState.acceptReanchor()`).
/// Uses `SecondaryButton`/`TertiaryButton`, not another `PrimaryButton`:
/// the screen's one primary CTA is "Confirm" (`docs/ui-spec.md` §5, "One
/// [primary] per screen"), so this card's two actions sit a step below it.
///
/// See `docs/phase-4-api-contract.md` "Agent A — Reflection UI", rule 5.
struct ReanchorOfferCard: View {
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Your plan is moving faster than you are. Reset the pace from where you are now?")
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)

                HStack(spacing: Space.s3) {
                    TertiaryButton("Not now", action: onDecline)
                    SecondaryButton("Reset pace", action: onAccept)
                }
            }
        }
    }
}

#Preview("ReanchorOfferCard") {
    ReanchorOfferCard(onAccept: {}, onDecline: {})
        .padding(Space.s5)
        .background(Palette.canvas)
}
