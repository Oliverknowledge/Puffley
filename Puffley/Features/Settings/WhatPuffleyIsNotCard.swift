import SwiftUI

/// What Puffley is, and the three things it is not.
///
/// Every other screen in this app is careful about a *specific* overclaim — a causal
/// one, a certainty one, a counterfactual one. This card states the general case once,
/// plainly, where someone can find it: Puffley counts what you tell it and offers what
/// you and your clinician chose. It does not diagnose, it does not prescribe, and it is
/// not an emergency service.
///
/// **Why this exists as a real screen rather than a legal footer.** A disclaimer set in
/// 9pt grey at the bottom of a scroll is written to be skipped, and the honesty of this
/// product is the product. The same claim made legibly, in the app's own voice, is worth
/// more than the same words hidden — and it is the sentence a clinician would want to
/// read before recommending this to anyone.
///
/// The wording avoids "medical advice" as a bare phrase because it invites the reading
/// that everything *else* here is medical advice. It names the three concrete things
/// instead, which is what someone actually needs to know.
struct WhatPuffleyIsNotCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(Copy.eyebrow)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
                .textCase(.uppercase)
                .kerning(0.6)

            Text(Copy.headline)
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: Space.s3) {
                ForEach(Copy.limits, id: \.self) { line in
                    HStack(alignment: .top, spacing: Space.s3) {
                        Image(systemName: "minus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.inkTertiary)
                            .padding(.top, 5)
                            .accessibilityHidden(true)
                        Text(line)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Text(Copy.emergency)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    enum Copy {
        static let eyebrow = "What Puffley is"

        static let headline =
            "Puffley counts what you log and offers what you — or you and your clinician — already chose. That is the whole job."

        /// Named concretely rather than as one blanket phrase. Someone reading this needs
        /// to know which questions to take elsewhere, not a legal formula.
        static let limits = [
            "It doesn't decide whether you have a condition, and it never tries to.",
            "It doesn't tell you what to take, or how much. Ask a prescriber.",
            "It doesn't replace your GP, your pharmacist, or a stop-smoking service."
        ]

        static let emergency =
            "If you feel unwell or unsafe, contact a health professional or your local emergency number. Puffley can't help with that."
    }
}

#if DEBUG
#Preview("What Puffley is") {
    ScrollView {
        WhatPuffleyIsNotCard()
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}
#endif
