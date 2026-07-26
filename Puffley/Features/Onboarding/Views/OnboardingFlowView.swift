import SwiftUI

/// The onboarding flow root. Switches on `state.step` and renders the matching
/// screen of the redesign (Arrive → Intent → Baseline → Horizon → Relief → Plan
/// → First pause). Each step is a distinct view type so SwiftUI gives it a fresh
/// identity on transition and its `OnboardingScaffold` replays the page entrance.
/// Navigation reads and drives `OnboardingState` exclusively — steps call
/// `advance()`/`goBack()`, and `firstPause` calls `complete()`.
///
/// A cross-fade smooths step-to-step transitions; both it and the page entrance
/// degrade to instant under Reduce Motion.
public struct OnboardingFlowView: View {
    @Bindable private var state: OnboardingState

    public init(state: OnboardingState) {
        self.state = state
    }

    public var body: some View {
        Group {
            switch state.step {
            case .arrive:
                ArriveStepView(state: state)
            case .intent:
                IntentStepView(state: state)
            case .baseline:
                BaselineStepView(state: state)
            case .horizon:
                HorizonStepView(state: state)
            case .relief:
                ReliefStepView(state: state)
            case .plan:
                PlanStepView(state: state)
            case .firstPause:
                FirstPauseStepView(state: state)
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: state.step)
    }
}

#Preview("Flow — arrive") {
    OnboardingFlowView(state: .preview(step: .arrive))
}

#Preview("Flow — horizon") {
    OnboardingFlowView(state: .preview(step: .horizon, baseline: "5"))
}

#Preview("Flow — plan") {
    OnboardingFlowView(state: .preview(step: .plan, baseline: "60"))
}
