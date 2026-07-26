import Foundation

/// Errors `OnboardingState` can throw from `complete()`. Store I/O errors
/// propagate as-is (see `OnboardingStore`); this case covers a domain
/// precondition the store never gets a chance to reject.
public enum OnboardingStateError: Error, Sendable {
    case invalidBaseline
}

/// The usage-context options offered on the `context` step (`ui-spec-v2` §8.3).
/// Onboarding-scoped and **ephemeral** — never persisted, never exported; used
/// only to colour the narrative copy.
public enum UsageContext: String, CaseIterable, Identifiable, Hashable, Sendable {
    case mornings
    case afterMeals
    case workStudy
    case socialising
    case boredom
    case stress
    case driving
    case windingDown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mornings: "Mornings"
        case .afterMeals: "After meals"
        case .workStudy: "Work/study"
        case .socialising: "Socialising"
        case .boredom: "Boredom"
        case .stress: "Stress"
        case .driving: "Driving"
        case .windingDown: "Winding down"
        }
    }

    public var systemImage: String {
        switch self {
        case .mornings: "sunrise"
        case .afterMeals: "fork.knife"
        case .workStudy: "desktopcomputer"
        case .socialising: "person.2"
        case .boredom: "hourglass"
        case .stress: "bolt.heart"
        case .driving: "car"
        case .windingDown: "moon.stars"
        }
    }
}

/// The motivation options offered on the `motivation` step (`ui-spec-v2` §8.4).
/// Onboarding-scoped and **ephemeral** — used only to personalise the
/// good-news copy. Never persisted, never exported.
public enum Motivation: String, CaseIterable, Identifiable, Hashable, Sendable {
    case health
    case money
    case control
    case fitness
    case confidence
    case freedom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .health: "Health"
        case .money: "Money"
        case .control: "Control"
        case .fitness: "Sport/fitness"
        case .confidence: "Confidence"
        case .freedom: "Freedom"
        }
    }

    public var systemImage: String {
        switch self {
        case .health: "heart"
        case .money: "banknote"
        case .control: "dial.medium"
        case .fitness: "figure.run"
        case .confidence: "sparkles"
        case .freedom: "bird"
        }
    }

    /// A short second-person phrase woven into the good-news reveal
    /// ("More control, less autopilot."). Copy only — no promise of outcome.
    public var goodNewsPhrase: String {
        switch self {
        case .health: "More air, less haze."
        case .money: "More money staying in your pocket."
        case .control: "More control, less autopilot."
        case .fitness: "More breath for the things you love."
        case .confidence: "More proof you can do hard things."
        case .freedom: "Less something you have to carry around."
        }
    }
}

/// What the user would count as a win (S1 · Intent). Single-select, **ephemeral**
/// — captured to personalise tone and never persisted or exported. Does not
/// assume abstinence; "cut down" and "take breaks" are first-class.
public enum WinIntent: String, CaseIterable, Identifiable, Hashable, Sendable {
    case cutDown
    case takeBreaks
    case quitEventually
    case understand

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cutDown: "Cut down, gently"
        case .takeBreaks: "Take real breaks"
        case .quitEventually: "Quit, eventually"
        case .understand: "Just understand it"
        }
    }
}

/// Drives the seven-screen onboarding redesign (Arrive → Intent → Baseline →
/// Horizon → Relief → Plan → First pause). Owns no persisted state of its own
/// until `complete()` — an incomplete run restarts at `.arrive` with nothing
/// partial written to the store. The intent/context/motivation selections are
/// **ephemeral**: they live here to personalise copy and are never handed to the
/// store or the export bundle.
@MainActor
@Observable
public final class OnboardingState {

    private let store: OnboardingStore

    public private(set) var step: OnboardingStep = .arrive
    public var baselineText: String = ""
    public var pace: TaperPace = .standard
    public var isEstimateHelperExpanded: Bool = false
    public var estimateTimesPerDay: Int = 10
    public var estimatePuffsPerTime: Int = 5
    public private(set) var isComplete: Bool = false

    /// Ephemeral narrative inputs — NEVER persisted, NEVER exported (contract
    /// §0). Held only to personalise onboarding copy.
    public var selectedContexts: Set<UsageContext> = []
    public var selectedMotivations: Set<Motivation> = []
    /// The S1 win (single-select). Ephemeral, like the above.
    public var selectedIntent: WinIntent?

    /// What a clinician's plan already established, when there is one.
    ///
    /// **Defaults, not a fait accompli.** The fields below arrive filled in and the
    /// patient confirms or changes them; `complete()` still builds the `TaperPlan` from
    /// whatever they end up agreeing to. That is what keeps a plan something a person
    /// consented to rather than something imposed on their phone.
    public private(set) var prefill: Prefill?

    public struct Prefill: Equatable, Sendable {
        public let clinician: String
        public let baseline: Int
        /// The verbatim words the number came from, so the screen can show the patient
        /// what their clinician actually said rather than asserting a figure.
        public let baselineSource: String
        public let target: Int?
        public let pace: TaperPace?
        public let reviewDate: Date?

        /// `nil` unless the plan is active and genuinely carries a taper — a plan with
        /// no numbers changes nothing about onboarding.
        public init?(_ plan: ContinuityPlan?) {
            guard let plan, let taper = plan.taper,
                  let clinician = ContinuityAuthority.clinicianName(plan: plan) else { return nil }
            self.clinician = clinician
            baseline = taper.currentPerDay.value
            baselineSource = taper.currentPerDay.source
            target = taper.targetPerDay?.value
            pace = taper.weeklyReductionPercent.flatMap(TaperPace.matching(percent:))
            reviewDate = plan.reviewDate
        }
    }

    /// - Parameter continuityPlan: the clinician's active plan. Defaulted to `nil` so
    ///   every existing call site — and standalone Puffley — is untouched.
    public init(store: OnboardingStore, continuityPlan: ContinuityPlan? = nil) {
        self.store = store
        guard let prefill = Prefill(continuityPlan) else { return }
        self.prefill = prefill
        baselineText = String(prefill.baseline)
        if let pace = prefill.pace { self.pace = pace }
    }

    public var baselineValidation: BaselineValidation {
        BaselineRules.validate(baselineText)
    }

    /// False only when the current step blocks — today that's the baseline
    /// entry with invalid input. Every other step can advance.
    public var canAdvance: Bool {
        switch step {
        case .baseline: baselineValidation.isValid
        default: true
        }
    }

    /// Delegates to the step's own rule so navigation and chrome share one
    /// source of truth.
    public var canGoBack: Bool { step.canGoBack }

    // MARK: - Projection helpers (pure, ephemeral)
    //
    // All computed from the EXISTING inputs (baseline, pace) via the existing
    // `TaperCurve` plus ×365 arithmetic. No new domain types, no stored fields.
    // Each returns 0 when the baseline is not yet valid so reveals stay safe.

    private var validatedBaseline: Int? {
        guard case .valid(let baseline) = baselineValidation else { return nil }
        return baseline
    }

    /// Retained name (Phase 2 tests depend on it): the four-week projected
    /// daily count for the current baseline + pace.
    public var fourWeekPreview: Int {
        guard let baseline = validatedBaseline else { return 0 }
        return TaperCurve.fourWeekPreview(baseline: baseline, pace: pace)
    }

    /// Horizon (S3): at today's pace, the count over the next day / week / month
    /// / year. Pure `baseline × n` — computed, never rounded for drama; `0` until
    /// the baseline validates so the reveal stays safe.
    public var annualPuffs: Int {
        guard let baseline = validatedBaseline else { return 0 }
        return baseline * 365
    }
    public var weeklyProjection: Int {
        guard let baseline = validatedBaseline else { return 0 }
        return baseline * 7
    }
    public var monthlyProjection: Int {
        guard let baseline = validatedBaseline else { return 0 }
        return baseline * 30
    }

    /// Good-news / plan-reveal: the four-week projected daily count. Alias of
    /// `fourWeekPreview` under the contract's name (§4).
    public var fourWeekTarget: Int { fourWeekPreview }

    /// Good-news / plan-reveal: how many fewer per day the four-week target is
    /// versus today. Clamped at 0.
    public var dailyReduction: Int {
        guard let baseline = validatedBaseline else { return 0 }
        return max(0, baseline - fourWeekTarget)
    }

    public func applyEstimateHelper() {
        baselineText = String(
            EstimateHelper.product(timesPerDay: estimateTimesPerDay, puffsPerTime: estimatePuffsPerTime)
        )
    }

    #if DEBUG
    /// Jump straight to a step, for `-onboardingStep`. Exists so the demo route can use
    /// the real state — including a clinician's pre-fill — rather than a preview whose
    /// numbers are hardcoded.
    public func jumpForDemo(to step: OnboardingStep) { self.step = step }
    #endif

    public func advance() {
        guard canAdvance else { return }
        let all = OnboardingStep.allCases
        guard let index = all.firstIndex(of: step), index + 1 < all.count else { return }
        step = all[index + 1]
    }

    public func goBack() {
        guard canGoBack else { return }
        let all = OnboardingStep.allCases
        guard let index = all.firstIndex(of: step), index > 0 else { return }
        step = all[index - 1]
    }

    /// Writes the anchor exactly once, at completion. Persists the SAME
    /// `TaperPlan` as before — the new ephemeral selections are never written.
    /// No other code path may call `store.save`.
    public func complete() throws {
        guard case .valid(let baseline) = baselineValidation else {
            throw OnboardingStateError.invalidBaseline
        }
        let plan = TaperPlan(
            anchorValue: Double(baseline),
            anchorDate: Calendar.current.startOfDay(for: Date()),
            weeklyReductionRate: pace.weeklyReductionRate,
            floorTarget: 1
        )
        try store.save(plan: plan, baseline: baseline, pace: pace)
        try store.markComplete()
        isComplete = true
    }

    /// Preview/test factory — no persistence, no store required. Seeds every
    /// input (including the ephemeral selections) so any step renders in
    /// isolation for #Preview/debug.
    public static func preview(step: OnboardingStep = .arrive,
                               baseline: String = "60",
                               pace: TaperPace = .standard,
                               contexts: Set<UsageContext> = [],
                               motivations: Set<Motivation> = [],
                               intent: WinIntent? = nil) -> OnboardingState {
        let state = OnboardingState(store: InMemoryOnboardingStore())
        state.baselineText = baseline
        state.pace = pace
        state.selectedContexts = contexts
        state.selectedMotivations = motivations
        state.selectedIntent = intent
        state.step = step
        return state
    }
}
