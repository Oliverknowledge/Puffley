import SwiftUI

/// "Dr Chen asked Puffley to offer this." — shown under the recommended move when a
/// clinician's Continuity Plan named it.
///
/// **Why this is not a `ProvenanceLevel`.** The shared vocabulary has three sources:
/// the engine's own record, the person's words, and Claude's reading. A clinician is
/// a fourth, and it outranks all three — it is a named human taking responsibility.
/// Adding a case to the shared enum would have changed every surface that switches
/// over it; this stays local, borrows the vocabulary's *shape* (leading glyph,
/// attributed sentence, quoted source), and claims none of its levels.
///
/// **Two voices, never blurred.** The first line is Puffley's, and it says only who
/// authorised the move — never that the move works, which would be a clinical
/// efficacy claim Puffley has no standing to make. The second is the clinician's
/// verbatim sentence, set as a quotation. Both strings were screened by
/// `ContinuityInterventions` before reaching this view.
struct ContinuityEndorsementNote: View {
    let attribution: ContinuityInterventions.Attribution

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                // A person-shaped mark: this came from a named human, not a sensor
                // and not a model. Deliberately not a medical glyph — Puffley does
                // not dress itself in clinical iconography.
                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(Typo.footnote.weight(.semibold))
                    .foregroundStyle(Palette.primary)
                    .accessibilityHidden(true)
                Text(RecommendationCopy.continuityEndorsement(attribution))
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("“\(attribution.source)”")
                .font(Typo.footnote)
                .italic()
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Endorsement note") {
    ContinuityEndorsementNote(attribution: .init(
        clinician: "Dr Chen",
        text: "Wait ten minutes before deciding",
        source: "If you can hold off ten minutes, most of them pass on their own."))
    .padding(Space.s5)
    .background(Palette.canvas)
}
#endif
