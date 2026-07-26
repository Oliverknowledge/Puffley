import SwiftUI

/// "Three difficult days in a row" — the one escalation a clinician set that Puffley
/// actually watches for.
///
/// **It suggests; it never acts.** No notification, no automatic booking, no message
/// sent anywhere. It appears on a screen the person chose to open, and going back to
/// their clinician remains entirely their decision.
///
/// **The condition is quoted, not paraphrased.** The clinician wrote "if you have three
/// difficult days in a row"; showing those words rather than Puffley's restatement is
/// what makes this their rule being honoured rather than the app deciding someone is
/// struggling.
struct EscalationSuggestionCard: View {
    let clinician: String
    /// The clinician's own condition text, when the plan carries it.
    let condition: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                    .foregroundStyle(Palette.accentInk)
                    .accessibilityHidden(true)
                Text(Copy.title)
                    .font(Typo.bodyEmphasis)
                    .foregroundStyle(Palette.inkPrimary)
            }

            if let condition {
                Text("“\(condition)”")
                    .font(Typo.footnote)
                    .italic()
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(Copy.body(clinician: clinician))
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.accentTint, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    enum Copy {
        /// States the fact, not a judgement. "Three days over your number" is something
        /// that happened; "you're struggling" would be Puffley deciding how it felt.
        static let title = "Three days over your number"

        /// Names the clinician, because the whole point is that *they* asked for this —
        /// and ends with the person's own choice rather than an instruction.
        static func body(clinician: String) -> String {
            "\(clinician) asked Puffley to mention it if this happened. "
                + "Booking in is up to you — nothing has been sent to anyone."
        }
    }
}

#if DEBUG
#Preview("Escalation suggestion") {
    EscalationSuggestionCard(clinician: "Dr Chen",
                             condition: "If you have three difficult days in a row")
        .padding(Space.s5)
        .background(Palette.canvas)
}
#endif
