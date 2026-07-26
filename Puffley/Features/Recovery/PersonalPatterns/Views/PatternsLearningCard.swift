import SwiftUI

/// The cold-start / learning card (personal-patterns contract §8, P4). Shows how
/// close each context is to an early observation, with a calm "still learning"
/// glyph — never a fabricated insight, never pressure to log more.
///
/// Every line comes from `PersonalPatternsCopy.learningLine`; this view invents
/// no copy and computes nothing. Mirrors `RiskWindowCard`'s learning-state
/// treatment (quiet icon + secondary text inside a `BaseCard`).
struct PatternsLearningCard: View {
    let learning: [LearningState]

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)

                ForEach(learning) { state in
                    Text(PersonalPatternsCopy.learningLine(state))
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Learning — single, 320pt") {
    ScrollView {
        PatternsLearningCard(learning: [PersonalPatternsPreview.learning])
            .padding(Space.s5)
    }
    .frame(width: 320)
    .background(Palette.canvas)
}

#Preview("Learning — single, 440pt") {
    ScrollView {
        PatternsLearningCard(learning: [PersonalPatternsPreview.learning])
            .padding(Space.s5)
    }
    .frame(width: 440)
    .background(Palette.canvas)
}

#Preview("Learning — multiple") {
    ScrollView {
        PatternsLearningCard(learning: [
            PersonalPatternsPreview.learning,
            LearningState(id: "learning|social", contextLabel: "social",
                          attemptsSoFar: 2, attemptsNeeded: 0),
        ])
        .padding(Space.s5)
    }
    .background(Palette.canvas)
}

#Preview("Learning — XXL Dynamic Type") {
    ScrollView {
        PatternsLearningCard(learning: [PersonalPatternsPreview.learning])
            .padding(Space.s5)
    }
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility2)
}
#endif
