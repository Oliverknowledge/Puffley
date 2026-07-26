import SwiftUI

/// The craving flow root (craving-recommendation contract §4). Switches on
/// `state.phase` and cross-fades between the reworked screens. Holds no state of
/// its own — every transition is driven by `CravingState` from inside the phase
/// views (mirrors `OnboardingFlowView`'s ownership split).
///
/// The caller presents this as a `fullScreenCover` and observes
/// `state.isFinished` to dismiss it; this view has no opinion on presentation.
public struct CravingFlowView: View {
    @Bindable private var state: CravingState

    public init(state: CravingState) {
        self.state = state
    }

    public var body: some View {
        Group {
            switch state.phase {
            case .recommendation, .escalation:
                RecommendationView(state: state)
            case .running:
                RunningView(state: state)
            case .outcome:
                OutcomeView(state: state)
            case .finalSupport:
                FinalSupportView(state: state)
            case .talkItThrough:
                TalkItThroughView(state: state)
            case .closed:
                ClosedView(state: state)
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.3), value: state.phase)
    }
}

#Preview("Flow — recommendation") {
    CravingFlowView(state: .preview(.recommendation))
}

#Preview("Flow — running") {
    CravingFlowView(state: .preview(.running, remaining: 240))
}

#Preview("Flow — outcome") {
    CravingFlowView(state: .preview(.outcome))
}

#Preview("Flow — escalation") {
    CravingFlowView(state: .preview(.escalation))
}

#Preview("Flow — final support") {
    CravingFlowView(state: .preview(.finalSupport))
}

#Preview("Flow — talk it through") {
    CravingFlowView(state: .preview(.talkItThrough))
}

#Preview("Flow — closed") {
    CravingFlowView(state: .preview(.closed))
}
