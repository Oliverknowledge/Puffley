import SwiftUI

/// "What's different today?" — the Minimum Question Policy made visible. Puffley
/// already recognises the pattern, so instead of re-asking what it knows, it asks
/// for the one missing thing, as a single tap. The framing line makes the restraint
/// explicit: it only asks when the answer could change what it does. Low-friction by
/// design — the antidote to questionnaire fatigue.
struct SurpriseQuestionView: View {
    let question: SurpriseQuestion
    /// Called with the chosen factor, or nil for "skip / not now".
    var onAnswer: (DifferenceFactor?) -> Void

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    VStack(spacing: Space.s3) {
                        ForEach(question.options) { factor in
                            chip(factor)
                        }
                    }
                    Button {
                        PuffleyHaptic.selection.perform(); onAnswer(nil)
                    } label: {
                        Text("Skip")
                            .font(Typo.subhead).foregroundStyle(Palette.inkTertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, Space.s1)
                    footnote
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            PuffleyMascot(.attentive, size: 52)
            Text(question.prompt)
                .font(Typo.display).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chip(_ factor: DifferenceFactor) -> some View {
        Button {
            PuffleyHaptic.commit.perform(); onAnswer(factor)
        } label: {
            HStack {
                Text(factor.title)
                    .font(Typo.headline).foregroundStyle(Palette.inkPrimary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.inkTertiary)
            }
            .padding(Space.s5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(factor.title)
    }

    /// The Minimum Question Policy, said plainly — this is the differentiator.
    private var footnote: some View {
        HStack(alignment: .top, spacing: Space.s2) {
            Image(systemName: "sparkles").foregroundStyle(Palette.primary).accessibilityHidden(true)
            Text("Puffley only asks this when today's answer could change what it does next — it already knows the rest.")
                .font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Space.s2)
    }
}

#if DEBUG
#Preview("What's different today") {
    SurpriseQuestionView(question: SurpriseQuestion(contextLabel: "hard work departures"), onAnswer: { _ in })
}
#endif
