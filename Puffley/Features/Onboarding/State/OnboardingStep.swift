import Foundation

/// The seven onboarding screens of the redesign
/// (`docs/claude-planner-onboarding` spec — Arrive → Intent → Baseline →
/// Horizon → Relief → Plan → First pause). The flow reflects → reveals →
/// relieves → belongs → acts, and ends *inside* the product (the first pause),
/// not on a completion screen.
///
/// Progress: the five journey steps `intent…plan` carry a 1-based
/// `progressIndex` (1…5) and show the bar; `arrive` and `firstPause` have `nil`
/// and no bar. Back navigation is the reversible head only (`intent ↔ baseline`);
/// everything from `horizon` onward is a forward-only guided sequence.
public enum OnboardingStep: Int, CaseIterable, Sendable {
    case arrive
    case intent
    case baseline
    case horizon
    case relief
    case plan
    case firstPause

    /// Total journey steps the progress bar counts (`intent…plan`).
    public static let progressTotal: Int = 5

    /// 1-based index among the five journey steps `intent…plan`; `nil` for the
    /// framing screens (arrive / first pause). The one-way reveals (horizon,
    /// relief) sit inside the counted range so the indicator keeps advancing.
    public var progressIndex: Int? {
        switch self {
        case .arrive: nil
        case .intent: 1
        case .baseline: 2
        case .horizon: 3
        case .relief: 4
        case .plan: 5
        case .firstPause: nil
        }
    }

    public var showsProgressBar: Bool { progressIndex != nil }

    /// Back is allowed only on the reversible head (`intent → arrive`,
    /// `baseline → intent`). The guided reveal sequence from `horizon` onward is
    /// forward-only, and `firstPause` is terminal.
    public var canGoBack: Bool {
        switch self {
        case .intent, .baseline: true
        case .arrive, .horizon, .relief, .plan, .firstPause: false
        }
    }
}
