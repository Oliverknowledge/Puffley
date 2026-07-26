import SwiftUI

/// S5 · Plan — the payoff. The user's number becomes a personal, gentle,
/// adjustable taper: Today → Tomorrow → In a month. All figures come from the
/// EXISTING `TaperCurve` for the chosen pace (nothing is saved here). A compact
/// pace control re-draws the plan live. One-way: no back — pace is changed here,
/// not by returning.
struct PlanStepView: View {
    @Bindable var state: OnboardingState

    private var baseline: Int {
        if case .valid(let value) = state.baselineValidation { return value }
        return 0
    }

    /// Transient plan mirroring what `complete()` will persist — read only for
    /// tomorrow's curve target. Nothing is saved here.
    private var plan: TaperPlan {
        TaperPlan(anchorValue: Double(baseline),
                  anchorDate: Calendar.current.startOfDay(for: Date()),
                  weeklyReductionRate: state.pace.weeklyReductionRate,
                  floorTarget: 1)
    }

    private var tomorrowTarget: Int {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return TaperCurve.curveTarget(on: tomorrow, plan: plan)
    }

    private var tomorrowFootnote: String? {
        let delta = baseline - tomorrowTarget
        return delta > 0 ? "\(delta) fewer than today." : nil
    }

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(alignment: .leading, spacing: Space.s6) {
                Text("Your pace — you can change it")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)

                VStack(spacing: Space.s4) {
                    StatReveal(label: "Today", value: baseline, unit: "a day", approximate: false)
                    StatReveal(label: "Tomorrow", value: tomorrowTarget, unit: "a day",
                               footnote: tomorrowFootnote, approximate: false)
                    StatReveal(label: "In a month", value: state.fourWeekTarget, unit: "a day")
                }

                pacePicker

                // The clinician's own choices, stated rather than assumed. The target
                // and the review date are shown here because this is the screen about
                // what happens next — and a plan that names both is the difference
                // between an app and an appointment.
                if let prefill = state.prefill {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        if let pace = prefill.pace {
                            Text("\(prefill.clinician) suggested \(pace.displayName.lowercased()).")
                        }
                        if let target = prefill.target {
                            Text("Their target for you: \(target) a day.")
                        }
                        if let review = prefill.reviewDate {
                            Text("You see \(prefill.clinician) again on \(review.formatted(.dateTime.day().month(.wide))).")
                        }
                    }
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }

                Text("Gentle enough to keep. Yours to adjust anytime.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } cta: {
            BottomCTABar(primaryTitle: "This feels right") {
                PuffleyHaptic.commit.perform()
                state.advance()
            }
        }
    }

    private var pacePicker: some View {
        HStack(spacing: Space.s2) {
            ForEach(TaperPace.allCases, id: \.self) { pace in
                let selected = state.pace == pace
                Button {
                    PuffleyHaptic.selection.perform()
                    state.pace = pace
                } label: {
                    Text(pace.displayName)
                        .font(Typo.subhead)
                        .foregroundStyle(selected ? .white : Palette.inkPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Space.s3)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(selected ? Palette.primary : Palette.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .strokeBorder(selected ? Color.clear : Palette.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pressable()
                .accessibilityLabel("\(pace.displayName) pace")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }
}

#Preview("Plan — steady, 5/day") {
    PlanStepView(state: .preview(step: .plan, baseline: "5")).frame(width: 320)
}

#Preview("Plan — faster, 60/day") {
    PlanStepView(state: .preview(step: .plan, baseline: "60", pace: .faster)).frame(width: 320)
}
