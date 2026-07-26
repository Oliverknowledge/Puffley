import SwiftUI

/// S2 · Baseline. The one number the taper genuinely needs. Reuses the exact
/// baseline entry + estimate helper + `BaselineRules` validation — only the copy
/// changes. Continue stays disabled until the number validates.
///
/// The question names its unit. It previously asked how many *times* a day the
/// person reached for their vape, while the field — and `EstimateHelper`, which
/// multiplies times × puffs — stored *puffs*. Anyone answering the question as
/// written under-reported by roughly the number of puffs they take per session,
/// and every downstream number (taper, targets, patterns) inherited that error.
struct BaselineStepView: View {
    @Bindable var state: OnboardingState
    @FocusState private var fieldFocused: Bool

    var body: some View {
        OnboardingScaffold(state: state) {
            VStack(alignment: .leading, spacing: Space.s6) {
                OnboardingHeading(
                    "About how many puffs a day?",
                    lead: "A rough guess is fine. Not sure? Work it out below."
                )

                VStack(alignment: .leading, spacing: Space.s3) {
                    LargeNumberField(text: $state.baselineText, placeholder: "0",
                                     fieldLabel: "Puffs a day", isFocused: $fieldFocused)

                    // What the clinician recorded, in their own words. The number is
                    // already in the field above; this says where it came from, so the
                    // patient is confirming something they can check rather than
                    // accepting a figure the app produced.
                    if let prefill = state.prefill {
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text("\(prefill.clinician) recorded \(prefill.baseline) a day.")
                                .font(Typo.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                            Text("“\(prefill.baselineSource)”")
                                .font(Typo.footnote)
                                .italic()
                                .foregroundStyle(Palette.inkTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }

                    if let message = state.baselineValidation.message {
                        Text(message)
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                estimateHelper
            }
            .task {
                guard !state.isEstimateHelperExpanded else { return }
                try? await Task.sleep(for: .milliseconds(350))
                fieldFocused = true
            }
        } cta: {
            BottomCTABar(primaryTitle: "That's about right", isEnabled: state.canAdvance) {
                PuffleyHaptic.commit.perform()
                fieldFocused = false
                state.advance()
            }
        }
    }

    @ViewBuilder
    private var estimateHelper: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            TertiaryButton(state.isEstimateHelperExpanded ? "Hide estimate helper" : "Help me estimate") {
                state.isEstimateHelperExpanded.toggle()
            }

            if state.isEstimateHelperExpanded {
                VStack(spacing: Space.s4) {
                    stepper(label: "Times per day", value: $state.estimateTimesPerDay,
                            range: EstimateHelper.timesPerDayRange)
                    stepper(label: "Puffs each time", value: $state.estimatePuffsPerTime,
                            range: EstimateHelper.puffsPerTimeRange)
                    // Show the product before committing it. The helper's whole
                    // job is to answer "what counts as one?", so the arithmetic
                    // it performs has to be visible — otherwise a number simply
                    // appears in the field with no stated unit.
                    SecondaryButton("Use this — about \(estimateTotal) puffs a day") {
                        state.applyEstimateHelper()
                        state.isEstimateHelperExpanded = false
                    }
                }
                .padding(Space.s4)
                .background(
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .fill(Palette.surfaceSunken)
                )
            }
        }
    }

    /// The same product `applyEstimateHelper()` will commit, shown on the button
    /// so the number is never a surprise.
    private var estimateTotal: Int {
        EstimateHelper.product(timesPerDay: state.estimateTimesPerDay,
                               puffsPerTime: state.estimatePuffsPerTime)
    }

    private func stepper(label: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(label)
                    .font(Typo.callout)
                    .foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: Space.s2)
                Text("\(value.wrappedValue)")
                    .font(Typo.headline)
                    .foregroundStyle(Palette.inkPrimary)
                    .monospacedDigit()
            }
        }
    }
}

#Preview("Baseline — valid") {
    BaselineStepView(state: .preview(step: .baseline, baseline: "5")).frame(width: 320)
}

#Preview("Baseline — empty, CTA disabled") {
    BaselineStepView(state: .preview(step: .baseline, baseline: "")).frame(width: 320)
}
