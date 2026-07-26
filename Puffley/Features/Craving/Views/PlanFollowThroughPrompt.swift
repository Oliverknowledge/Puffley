import SwiftUI

/// The prepared-action follow-through capture (personal-patterns contract §2, §5,
/// P5). A quiet, non-punitive prompt shown on the compassionate close ONLY when
/// this episode began from a consented pre-arm. It asks whether the user did the
/// support action they had planned — a truth kept **separate** from the vaping
/// outcome — with three shame-free, visually identical options.
///
/// Design invariants (contract §2, P5; craving-recommendation §5 symmetry rule):
/// - **Symmetric.** All three options use the SAME quiet treatment, the SAME
///   selection haptic, and the SAME label colour. Nothing marks "I didn't" as
///   failure or "I did" as the main action — to sighted users or to assistive
///   tech.
/// - **Never the outcome.** After answering, the reassurance restates that the
///   follow-through is recorded separately from how the moment turned out, so it
///   is never read as the vaping result.
/// - **Non-blocking.** This lives above "Done"; it adds no interaction to the M5
///   count and "Done" is always tappable whether or not it has been answered.
///   Visually secondary to the close itself.
struct PlanFollowThroughPrompt: View {
    /// Called once with the chosen follow-through; wired to
    /// `CravingState.recordPlanFollowThrough`.
    let onAnswer: (PlanFollowThrough) -> Void

    @State private var answer: PlanFollowThrough?

    /// The three options, in a fixed shame-free order. Exposed for the symmetry
    /// tests so they assert against the same source the UI renders.
    static let options: [(title: String, value: PlanFollowThrough)] = [
        ("I did", .followed),
        ("Partly", .partial),
        ("I didn't", .notFollowed),
    ]

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("Did you do your prepared action?")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if answer == nil {
                    HStack(spacing: Space.s2) {
                        ForEach(Self.options, id: \.value) { option in
                            OptionButton(title: option.title) {
                                PuffleyHaptic.selection.perform()
                                answer = option.value
                                onAnswer(option.value)
                            }
                        }
                    }
                } else {
                    Text("Recorded separately from how the moment turned out.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.easeInOut(duration: 0.25), value: answer)
        }
    }

    /// One equal-weight, quiet option. Every option is this exact treatment — a
    /// `surface` pill with a hairline border and a `primary` label — so the three
    /// are indistinguishable in weight. Each takes an equal share of the row
    /// (`maxWidth: .infinity`) so the row can never overflow horizontally, and the
    /// label scales down rather than truncating at large text sizes.
    private struct OptionButton: View {
        let title: String
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(Typo.callout)
                    .foregroundStyle(Palette.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .fill(Palette.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
        }
    }
}

#Preview("Follow-through — unanswered, 320pt") {
    PlanFollowThroughPrompt { _ in }
        .padding(Space.s5)
        .frame(width: 320)
        .background(Palette.canvas)
}

#Preview("Follow-through — 440pt") {
    PlanFollowThroughPrompt { _ in }
        .padding(Space.s5)
        .frame(width: 440)
        .background(Palette.canvas)
}

#Preview("Follow-through — XXL Dynamic Type") {
    PlanFollowThroughPrompt { _ in }
        .padding(Space.s5)
        .frame(width: 320)
        .background(Palette.canvas)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
