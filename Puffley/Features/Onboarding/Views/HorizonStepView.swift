import SwiftUI

/// S3 · Horizon — the accumulation moment. At today's pace, a day compounds into
/// a year. Rows reveal top-to-bottom with a numeric count-up, the year landing
/// largest. Every figure is `baseline × n` from `OnboardingState` — computed,
/// never rounded for drama. Framed forward ("at today's pace") so it reads as a
/// path ahead, not damage done. One-way: no back.
///
/// NOTE: this is the stacked-reveal form the spec's phone mockup shows; the
/// fuller "receding horizon" parallax is a future motion polish and is not
/// required for the insight to land.
struct HorizonStepView: View {
    @Bindable var state: OnboardingState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = [false, false, false, false]

    private var baseline: Int {
        if case .valid(let value) = state.baselineValidation { return value }
        return 0
    }

    private var rows: [(label: String, value: Int, emphasized: Bool)] {
        [("Tomorrow", baseline, false),
         ("This week", state.weeklyProjection, false),
         ("This month", state.monthlyProjection, false),
         ("This year", state.annualPuffs, true)]
    }

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(alignment: .leading, spacing: Space.s5) {
                Spacer(minLength: Space.s5)

                Text("At today's pace")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)

                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        rowView(row, visible: shown[index])
                        if index < rows.count - 1 {
                            Divider().overlay(Palette.hairline)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilitySummary)
        } cta: {
            BottomCTABar(primaryTitle: "Continue") {
                PuffleyHaptic.commit.perform()
                state.advance()
            }
        }
        .task { await reveal() }
    }

    private func rowView(_ row: (label: String, value: Int, emphasized: Bool), visible: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Text(row.label)
                .font(row.emphasized ? Typo.headline : Typo.body)
                .foregroundStyle(Palette.inkSecondary)
            Spacer(minLength: Space.s2)
            Text((visible ? row.value : 0).formatted())
                .font(row.emphasized ? Typo.display : Typo.title2)
                .foregroundStyle(row.emphasized ? Palette.primary : Palette.inkPrimary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.vertical, Space.s3)
        .opacity(visible ? 1 : 0)
        .offset(y: visible ? 0 : 8)
    }

    private func reveal() async {
        guard !reduceMotion else {
            shown = [true, true, true, true]
            return
        }
        for index in shown.indices {
            try? await Task.sleep(for: .milliseconds(index == 0 ? 300 : 420))
            withAnimation(.easeOut(duration: 0.5)) { shown[index] = true }
            PuffleyHaptic.selection.perform()
        }
    }

    private var accessibilitySummary: String {
        "At today's pace: \(baseline.formatted()) tomorrow, "
            + "\(state.weeklyProjection.formatted()) this week, "
            + "\(state.monthlyProjection.formatted()) this month, "
            + "\(state.annualPuffs.formatted()) this year."
    }
}

#Preview("Horizon — 5/day") {
    HorizonStepView(state: .preview(step: .horizon, baseline: "5")).frame(width: 320)
}

#Preview("Horizon — 60/day, XXL") {
    HorizonStepView(state: .preview(step: .horizon, baseline: "60"))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .accessibility2)
}
