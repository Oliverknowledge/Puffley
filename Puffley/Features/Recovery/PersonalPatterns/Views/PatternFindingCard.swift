import SwiftUI

/// A single Personal Patterns finding (personal-patterns contract §8). Card
/// anatomy: a quiet context heading, the observational sentence, a coverage chip
/// ("Early/Moderate observation · N moments across D days"), a low-emphasis
/// "How was this calculated?" affordance, and the one-line observational
/// disclaimer as a footnote.
///
/// EVERY user-facing string comes from `PersonalPatternsCopy` — this view
/// computes no number, ranks nothing, and adds no causal or praising wording. A
/// `.preparedComparison` finding's sentence already carries both arms, so it is
/// rendered as-is. The whole card is one combined VoiceOver element.
struct PatternFindingCard: View {
    let finding: PersonalPatternFinding

    @State private var showingHowCalculated = false

    private var contextHeading: String {
        let label = finding.contextLabel
        guard let first = label.first else { return label }
        return first.uppercased() + label.dropFirst()
    }

    private var sentence: String { PersonalPatternsCopy.findingSentence(finding) }
    private var chip: String { PersonalPatternsCopy.coverageChip(finding) }
    private var disclaimer: String { PersonalPatternsCopy.observationalDisclaimer() }

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                // The observation and its coverage read as one unit — the proof.
                // The context heading sits close above the sentence it labels; the
                // chip is bound tightly under it (contract §4.1 grouping).
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(contextHeading)
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(sentence)
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    CoverageChip(text: chip)
                        .padding(.top, Space.s1)
                }

                // The observational caveat is set apart and quiet — a footnote to
                // the proof above, on the shared provenance language (observation,
                // not proof), never competing with the observation itself.
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(disclaimer)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    TertiaryButton("How was this calculated?") {
                        PuffleyHaptic.selection.perform()
                        showingHowCalculated = true
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // One combined label so VoiceOver reads the finding as a single calm
        // statement; the "How was this calculated?" button stays a separate,
        // focusable control inside it.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(contextHeading). \(sentence) \(chip).")
        .sheet(isPresented: $showingHowCalculated) {
            HowCalculatedSheet()
        }
    }
}

/// The coverage chip — a quiet pill carrying the observation strength and its
/// sample size. Text is supplied by `PersonalPatternsCopy.coverageChip`; this is
/// purely presentational.
private struct CoverageChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typo.caption)
            .foregroundStyle(Palette.primary)
            .padding(.horizontal, Space.s3)
            .padding(.vertical, Space.s1)
            .background(
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .fill(Palette.primaryTint)
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Finding — moderate, 320pt") {
    ScrollView {
        PatternFindingCard(finding: PersonalPatternsPreview.moderateFinding)
            .padding(Space.s5)
    }
    .frame(width: 320)
    .background(Palette.canvas)
}

#Preview("Finding — moderate, 440pt") {
    ScrollView {
        PatternFindingCard(finding: PersonalPatternsPreview.moderateFinding)
            .padding(Space.s5)
    }
    .frame(width: 440)
    .background(Palette.canvas)
}

#Preview("Finding — early") {
    ScrollView {
        PatternFindingCard(finding: PersonalPatternsPreview.earlyFinding)
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("Finding — comparison") {
    ScrollView {
        PatternFindingCard(finding: PersonalPatternsPreview.comparisonFinding)
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("Finding — XXL Dynamic Type") {
    ScrollView {
        PatternFindingCard(finding: PersonalPatternsPreview.moderateFinding)
            .padding(Space.s5)
    }
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility2)
}
#endif
