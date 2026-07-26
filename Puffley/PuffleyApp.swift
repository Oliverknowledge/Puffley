import SwiftUI
import UserNotifications

/// Application entry point.
///
/// Owned by the orchestrator. Agents must not edit this file.
///
/// Routes on onboarding completion:
/// - not complete (fresh install, or an incomplete run) → `OnboardingFlowView`
/// - complete → `TodayView`, built from the persisted `TaperPlan` plus a
///   `SwiftDataPuffStore` for puff entries.
///
/// An incomplete run always restarts at `.arrive`; no partial onboarding state
/// is persisted. The Progress / Settings tabs arrive in later phases; Today is
/// the whole post-onboarding surface for now.
@main
struct PuffleyApp: App {

    @State private var root = RootRouter()
    /// The selected loop surface — carried forward by the loop's continuation
    /// (e.g. the "what changed" card → the Prepare surface). DEBUG launch args
    /// `-startTabPrepare` / `-startTabLearn` open straight onto a tab for
    /// screenshot verification (simctl has no tap primitive).
    @State private var selectedTab: RootTab = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-startTabPrepare") { return .prepare }
        if args.contains("-startTabLearn") { return .learn }
        #endif
        return .now
    }()
    @Environment(\.scenePhase) private var scenePhase

    /// Split out of `body`: with the plan-consent sheet attached, the
    /// WindowGroup expression stopped type-checking in reasonable time.
    @ViewBuilder
    private var rootContent: some View {
        Group {
            switch root.destination {
            case .loading:
                // Qualified: Phase 5's `ProgressView` (the Progress screen)
                // shadows SwiftUI's built-in spinner in this module.
                SwiftUI.ProgressView()
            case .onboarding(let state):
                OnboardingFlowView(state: state)
            case .today(let state):
                RootTabView(selectedTab: $selectedTab,
                            today: state,
                            makeProgress: { root.makeProgressState() },
                            makeReflection: { root.makeReflectionState() },
                            makeCraving: { root.makeCravingState() },
                            makeExport: { root.makeExportService() },
                            currentPlan: root.settingsPlan,
                            onAdjustBaseline: { root.adjustBaseline(to: $0) },
                            makeSession: { root.makeSessionState() },
                            makeCravingOptions: { root.makeCravingOptions() },
                            makeClinicSession: { root.makeClinicSession() },
                            onReflected: { root.refresh() },
                            recovery: root.recoveryState,
                            recoveryPreferences: root.recoveryPreferencesRef,
                            makeClaudePlanner: { root.makeClaudePlannerState() },
                            makePatterns: { root.makePatternsState() },
                            makePassport: { root.makePassportSnapshot(progress: $0) },
                            claudePreferences: root.claudePreferencesRef,
                            onDeleteClaudePlan: { root.claudePlanCacheRef.clear() },
                            agentSection: AnyView(AgentSettingsSection(
                                optedIn: Binding(get: { root.agentOptedIn },
                                                 set: { root.agentOptedIn = $0 }),
                                monitor: root.workRegionMonitor,
                                onEnable: { root.startAgentSensing() },
                                onDisable: { root.workRegionMonitor.stop() })),
                            autonomy: root.strongestAutonomy(),
                            goal: Binding(get: { root.recoveryGoal },
                                          set: { root.recoveryGoal = $0 }))
            case .reflection(let state):
                ReflectionView(state: state)
            case .progress(let state):
                // DEBUG visual-validation route (`-seedToProgress`): mirrors the
                // real Learn header — the Passport first, then the recovery card
                // when its state is available — so both are screenshot-verifiable
                // without a tap primitive.
                ProgressView(state: state, recoveryHeader: AnyView(
                    VStack(spacing: Space.s5) {
                        if let snapshot = root.makePassportSnapshot(progress: state.report) {
                            RecoveryPassportCard(snapshot: snapshot)
                        }
                        if let recovery = root.recoveryState {
                            RiskWindowCard(state: recovery)
                        }
                        // The signpost is part of the real Learn header, so it
                        // belongs here too or this route stops mirroring it.
                        // Inert action: this route exists to be screenshotted.
                        CessationSupportSignpost(onOpenSupport: {})
                    }))
            case .craving(let state):
                CravingFlowView(state: state)
            case .settings(let service):
                SettingsView(makeExport: { service },
                             currentPlan: root.settingsPlan,
                             agentSection: AnyView(AgentSettingsSection(
                                optedIn: Binding(get: { root.agentOptedIn },
                                                 set: { root.agentOptedIn = $0 }),
                                monitor: root.workRegionMonitor,
                                onEnable: { root.startAgentSensing() },
                                onDisable: { root.workRegionMonitor.stop() })),
                             cravingOptions: root.makeCravingOptions(),
                             savedQuestions: DefaultClinicalQuestionStore.shared)
            case .sessionDebug(let state):
                SessionView(state: state)
            case .baselineDebug(let plan):
                AdjustBaselineView(currentPlan: plan) { _ in }
            case .claudePlan(let state):
                PrepareWithClaudeContainer(state: state, onPrepareReminder: {},
                                           onStartDelay: {}, onDismiss: {})
            case .personalPatterns(let state):
                PersonalPatternsView(state: state)
            case .cravingReplay(let state):
                ReplayView(state: state)
            case .cessationSupport:
                CessationSupportView()
            case .clinicConsultation(let state):
                ClinicFlowView(state: state)
            case .loopOutcome(let state):
                EpisodeOutcomeView(state: state)
            case .failed(let message):
                StoreFailureView(message: message)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            rootContent
            .task {
                root.start()
                // Cold launch from the Action Button: consume the hand-off once the
                // app has resolved (the intent's perform() has already run).
                root.consumeActionButtonHandoff()
                // Begin real-world sensing (no-op unless opted in + region saved).
                root.startAgentSensing()
            }
            .continuityPlanImport(root)
            .onChange(of: root.onboardingDidComplete) { _, didComplete in
                if didComplete { root.refresh() }
            }
            // Warm launch: the Action Button opens the app, which becomes active —
            // consume the hand-off and present the craving flow.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { root.consumeActionButtonHandoff() }
            }
            // A tapped pre-arm reminder opens a pre-filled delay here — one
            // deliberate tap starts it; nothing runs on its own (contract §0).
            .fullScreenCover(item: Binding(get: { root.pendingPreparedLaunch },
                                           set: { root.pendingPreparedLaunch = $0 }),
                             onDismiss: {
                                 // After the pause is gone, close the loop for an
                                 // agent-initiated pause: its outcome becomes an
                                 // episode and the "what changed" card is shown. A
                                 // no-op for an ordinary pre-arm (no agent context).
                                 root.finishAgentEpisode(cravingOutcome: root.capturedCravingOutcome)
                                 root.capturedCravingOutcome = nil
                             }) { request in
                if let state = root.makePreparedCravingState(minutes: request.minutes) {
                    CravingFlowView(state: state)
                        .onChange(of: state.isFinished) { _, finished in
                            if finished {
                                root.capturedCravingOutcome = root.latestCravingOutcome()
                                root.pendingPreparedLaunch = nil
                                root.recoveryState?.refresh()
                            }
                        }
                }
            }
            // The Action Button ("I'm having a craving") opens Puffley straight into
            // the craving flow — the same experience as the in-app button.
            .fullScreenCover(item: Binding(get: { root.pendingActionCraving },
                                           set: { root.pendingActionCraving = $0 })) { _ in
                if let state = root.makeCravingState() {
                    CravingFlowView(state: state)
                        .onChange(of: state.isFinished) { _, finished in
                            if finished { root.pendingActionCraving = nil }
                        }
                }
            }
            // The Real-World Recovery Agent's one proactive surface: a calm,
            // cancellable nudge presented over whatever is on screen. "Start my
            // pause" runs the real prepared pause via `pendingPreparedLaunch`.
            .sheet(isPresented: Binding(get: { root.realWorldAgent.pendingNudge != nil },
                                        set: { if !$0 { root.realWorldAgent.dismiss() } }),
                   onDismiss: {
                       // Launch the real prepared pause only after the sheet is
                       // gone — this is the seam that makes "Start my pause" run
                       // the actual delay (and its Live Activity).
                       if let minutes = root.agentAcceptedMinutes {
                           root.agentAcceptedMinutes = nil
                           root.pendingPreparedLaunch = PreparedLaunchRequest(minutes: minutes)
                       }
                   }) {
                AgentNudgeSheet(state: root.realWorldAgent)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            // The closed loop, made visible: after an agent episode is recorded,
            // show What happened / What Puffley learned / What changes next.
            .fullScreenCover(item: Binding(get: { root.pendingLoopOutcome },
                                           set: { root.pendingLoopOutcome = $0 })) { _ in
                EpisodeOutcomeView(state: root.recoveryLoop,
                                   onDone: { root.pendingLoopOutcome = nil },
                                   onSeePlan: {                 // the loop continues, forward
                                       root.pendingLoopOutcome = nil
                                       selectedTab = .prepare   // tomorrow's plan lives on Prepare
                                   })
            }
            // The "rule vs. Puffley" transparency card — the AI-necessity beat.
            .fullScreenCover(isPresented: Binding(
                get: { root.pendingReasoningComparison != nil },
                set: { if !$0 { root.pendingReasoningComparison = nil } })) {
                if let comparison = root.pendingReasoningComparison {
                    AgentReasoningCompareView(comparison: comparison,
                                              onDone: { root.pendingReasoningComparison = nil },
                                              isReading: root.reasoningComparisonIsReading)
                }
            }
            // The Recovery Strategy review — Claude proposes, the engine disposed, and
            // this shows what Puffley is coming to understand, observationally.
            .fullScreenCover(isPresented: Binding(
                get: { root.pendingStrategyReview != nil },
                set: { if !$0 { root.pendingStrategyReview = nil } })) {
                if let result = root.pendingStrategyReview {
                    StrategyView(result: result, onDone: { root.pendingStrategyReview = nil })
                }
            }
            // A slip is data, not a reset — the post-lapse strategy revision.
            .fullScreenCover(isPresented: Binding(
                get: { root.pendingSlipRecovery != nil },
                set: { if !$0 { root.pendingSlipRecovery = nil } })) {
                if let result = root.pendingSlipRecovery {
                    SlipRecoveryView(result: result, onDone: { root.pendingSlipRecovery = nil })
                }
            }
            // The Minimum Question Policy's one justified question — "what's different today?"
            .fullScreenCover(isPresented: Binding(
                get: { root.pendingSurpriseQuestion != nil },
                set: { if !$0 { root.pendingSurpriseQuestion = nil } })) {
                if let question = root.pendingSurpriseQuestion {
                    SurpriseQuestionView(question: question,
                                         onAnswer: { root.answerSurpriseQuestion($0) })
                }
            }
        }
    }
}

/// Resolves which root destination to show, and rebuilds it when onboarding
/// finishes. Kept in this file because routing is orchestrator-owned.
@MainActor
@Observable
final class RootRouter {

    enum Destination {
        case loading
        case onboarding(OnboardingState)
        case today(TodayState)
        case reflection(ReflectionState)   // DEBUG visual-validation entry only
        case progress(ProgressState)       // DEBUG visual-validation entry only
        case craving(CravingState)         // DEBUG visual-validation entry only
        case settings(ExportService?)      // DEBUG visual-validation entry only
        case sessionDebug(SessionState)    // DEBUG visual-validation entry only
        case baselineDebug(TaperPlan)      // DEBUG visual-validation entry only
        case claudePlan(ClaudePlannerState) // DEBUG visual-validation entry only
        case personalPatterns(PersonalPatternsState) // DEBUG visual-validation entry only
        case cravingReplay(ReplayState)    // DEBUG visual-validation entry only
        case loopOutcome(RecoveryLoopState) // DEBUG visual-validation entry only
        case cessationSupport               // DEBUG visual-validation entry only
        case clinicConsultation(ClinicSessionState) // DEBUG visual-validation entry only
        case failed(String)
    }

    private(set) var destination: Destination = .loading
    private var store: OnboardingStore?

    // Phase 4: shared dependencies retained so Reflection can be built with the
    // SAME target store Today materialises into — the reflected target must
    // show on tomorrow's Today.
    private var puffStore: PuffStore?
    private var targetStore: DailyTargetStore?
    private var currentPlan: TaperPlan?
    private var cravingStore: CravingStore?
    private var sessionStore: VapeSessionStore?
    private let notifications: DelayNotificationScheduling = UserNotificationScheduler()

    // Recovery phase (recovery-engine contract §9). One shared `RecoveryState`
    // backs both the Progress card and the Settings mode picker, so a mode
    // change on one surface is reflected on the other. The scheduler and
    // preferences are process-lived; the preparation store is opened alongside
    // the other feature stores in `resolve`/seed.
    private let recoveryPreferences = UserDefaultsRecoveryPreferences()
    private let preparationScheduler: PreparationScheduling = UserNotificationPreparationScheduler()
    private var preparationStore: PreparationStore?
    /// The clinician's Continuity Plan, when one has been handed over. `nil` is the
    /// normal state — the app is complete without a clinician, and every boundary
    /// it enforces holds whether or not this is set.
    private var continuityPlanStore: ContinuityPlanStore?
    /// Set when a plan imports, so the app can visibly confirm it landed. A demo
    /// that imports silently is indistinguishable from one that failed.
    /// A decoded plan awaiting the person's consent. Nothing is stored until they
    /// accept — see `importContinuityPlan(from:)`.
    private(set) var pendingPlan: PendingPlan?
    private(set) var pendingPlanError: ContinuityPlanError?
    /// Set when the store refused the write. The plan stays pending.
    private(set) var planWriteFailed = false

    /// `.sheet(item:)` needs identity; `ContinuityPlan` is a value type keyed by
    /// planId, and re-importing the same plan should re-confirm rather than be
    /// swallowed as "already showing", so the wrapper carries a fresh id.
    struct PendingPlan: Identifiable { let id = UUID(); let plan: ContinuityPlan }
    private(set) var recoveryState: RecoveryState?
    /// Exposed so Settings' mode picker binds to the very same preferences the
    /// live `RecoveryState` reads.
    var recoveryPreferencesRef: RecoveryPreferences { recoveryPreferences }

    // Claude preparation planner (claude-planner-api-contract). Consent + saved
    // plan persist across launches; the client is chosen per-launch (fixture for
    // the offline demo, the proxy otherwise).
    private let claudePreferences: ClaudePreferences = UserDefaultsClaudePreferences()
    private let claudePlanCache: ClaudePlanCache = UserDefaultsClaudePlanCache()
    var claudePreferencesRef: ClaudePreferences { claudePreferences }
    var claudePlanCacheRef: ClaudePlanCache { claudePlanCache }

    // Craving recommendation phase (craving-recommendation contract §1, §8, §4).
    // The Tiny Action store is process-lived (app-group backed) and shared by
    // every craving flow.
    private let tinyActionStore: TinyActionStore = UserDefaultsTinyActionStore()

    /// The Settings "During a craving" model, over the SAME Tiny Action store the
    /// craving flow reads — so toggling an option there changes what appears here.
    func makeCravingOptions() -> CravingOptionsState? { CravingOptionsState(store: tinyActionStore) }

    /// The in-moment "Talk it through" client. Falls back to the deterministic
    /// on-device fixture (M1) unless the user has consented to Claude — the same
    /// privacy gate as the planner — and DEBUG `-claudeFixture` always forces it.
    private func makeMomentClient() -> ClaudeMomentClient {
        var useFixture = !claudePreferences.claudeEnabled
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-claudeFixture") { useFixture = true }
        #endif
        return useFixture ? FixtureClaudeMomentClient() : HTTPClaudeMomentClient()
    }

    /// The understanding provider for "what's making this harder?". Uses the
    /// Claude-backed provider (which itself falls back to on-device) only with
    /// consent; otherwise the deterministic on-device provider — so the raw words
    /// are never sent without consent (craving-understanding U7).
    private func makeUnderstandingProvider() -> UnderstandingProvider {
        var onDeviceOnly = !claudePreferences.claudeEnabled
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-claudeFixture") { onDeviceOnly = true }
        #endif
        return onDeviceOnly ? OnDeviceUnderstandingProvider() : ClaudeUnderstandingProvider()
    }

    /// The replay reconstruction provider (craving-replay contract §5). Claude-backed
    /// (falls back to deterministic) only with consent; otherwise deterministic — the
    /// person's words are never sent without consent.
    private func makeReplayProvider() -> ReplayProvider {
        var onDeviceOnly = !claudePreferences.claudeEnabled
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-claudeFixture") { onDeviceOnly = true }
        #endif
        return onDeviceOnly ? DeterministicReplayProvider() : HTTPReplayProvider()
    }

    /// Builds the Claude planner over the CURRENT recovery insight — only when a
    /// qualifying window exists (contract §9). DEBUG `-claudeFixture` forces the
    /// offline fixture client (and the subtle "example" marker); otherwise the
    /// real proxy client is used, and any failure falls back deterministically.
    func makeClaudePlannerState() -> ClaudePlannerState? {
        guard let recoveryState, recoveryState.insight.riskWindow != nil else { return nil }
        var useFixture = false
        #if DEBUG
        useFixture = ProcessInfo.processInfo.arguments.contains("-claudeFixture")
        #endif
        let client: ClaudePlannerClient = useFixture ? FixtureClaudePlannerClient() : HTTPClaudePlannerClient()
        return ClaudePlannerState(insight: recoveryState.insight,
                                  defaultDelay: recoveryState.selectedDuration,
                                  client: client,
                                  preferences: claudePreferences,
                                  cache: claudePlanCache,
                                  source: useFixture ? .fixture : .live)
    }

    /// Set when the user taps a pre-arm notification; the root view presents a
    /// pre-filled delay in response (recovery-engine contract §0, §5). Nothing
    /// starts on its own — this only surfaces the one-tap start.
    var pendingPreparedLaunch: PreparedLaunchRequest?

    /// The Real-World Recovery Agent. A real-world signal → Claude proposal →
    /// deterministic policy may surface `realWorldAgent.pendingNudge`, which the
    /// root presents. On accept it launches the ACTUAL prepared pause through the
    /// same `pendingPreparedLaunch` path a tapped pre-arm uses — so the delay's
    /// Live Activity starts exactly as it does everywhere else. Lazily created so
    /// its `onAccept` can capture `self`.
    private var _realWorldAgent: RealWorldAgentState?
    var realWorldAgent: RealWorldAgentState {
        if let agent = _realWorldAgent { return agent }
        let agent = RealWorldAgentState(onAccept: { [weak self] record in
            // Record intent only; the prepared pause is launched from the nudge
            // sheet's onDismiss so a fullScreenCover never tries to present while
            // the sheet is still dismissing (SwiftUI drops the second one).
            self?.agentAcceptedMinutes = DelayDuration.standard.minutes
            // Remember the agent's context so, when the resulting pause finishes,
            // its outcome becomes a closed-loop episode.
            self?.agentEpisodeContext = record
        })
        _realWorldAgent = agent
        return agent
    }

    /// Set when the agent nudge is accepted; consumed after the nudge sheet fully
    /// dismisses to launch the real prepared pause.
    var agentAcceptedMinutes: Int?

    /// The agent context behind the current prepared pause (nil for a non-agent
    /// pre-arm). Consumed when the pause finishes to build the loop episode.
    var agentEpisodeContext: AgentAuditRecord?

    /// The just-finished pause's outcome, captured before the cover dismisses so
    /// the loop episode can be built in the cover's `onDismiss`.
    var capturedCravingOutcome: CravingOutcome?

    /// The user's optional recovery goal (gradual / quit-by-date / relapse
    /// prevention). Persisted; defaults to gradual reduction = the app's existing
    /// behaviour, so it changes nothing until the user picks something.
    private let recoveryGoalStore = RecoveryGoalStore(defaults: UserDefaults(suiteName: SharedStore.appGroupID) ?? .standard)

    /// The consultation session, with the app's real voice and its real stores.
    ///
    /// The stores are the whole point. Approving a plan has to write three things — the
    /// plan document, the recovery goal, and the taper the app actually computes with —
    /// and until this existed the production entry point (Settings → "Record a
    /// consultation") passed none of them, so it wrote only the first. The Passport
    /// reported "Dr Chen agreed — 5 a day" while Today went on deriving "puffs left" from
    /// whatever baseline onboarding had guessed. The consultation looked decorative
    /// because, in every respect that changes behaviour, it was.
    func makeClinicSession() -> ClinicSessionState {
        ClinicSessionState(speaker: HTTPConsultationSpeaker(),
                           goalStore: recoveryGoalStore,
                           onboardingStore: store)
    }
    private var _recoveryGoal: RecoveryGoal?
    var recoveryGoal: RecoveryGoal {
        get {
            if let g = _recoveryGoal { return g }
            let g = recoveryGoalStore.load() ?? RecoveryGoal()
            _recoveryGoal = g
            return g
        }
        set { _recoveryGoal = newValue; recoveryGoalStore.save(newValue) }
    }

    /// The one shared recovery model + loop. Persisted so learning survives.
    /// (Backing-optional + computed getter because `@Observable` disallows `lazy`.)
    private var _recoveryLoop: RecoveryLoopState?
    var recoveryLoop: RecoveryLoopState {
        if let loop = _recoveryLoop { return loop }
        let loop = RecoveryLoopState(store: UserDefaultsRecoveryStateStore())
        _recoveryLoop = loop
        return loop
    }

    /// The autonomy of the context Puffley has learned most about — drives the
    /// Prepare surface's "still learning → handles it for you" evolution. `nil` when
    /// no context has any evidence yet (the app is brand new).
    func strongestAutonomy() -> AutonomyAssessment? {
        let state = recoveryLoop.currentState
        let contexts = state.highRiskContexts.map(\.placeLabel)
        // Consider learned contexts, plus any place that already has episodes.
        let labels = Set(contexts).union(state.recentEpisodes.map(\.placeLabel)).filter { !$0.isEmpty }
        let assessments = labels.map { label in
            RecoveryAutonomy.assess(contextLabel: label,
                                    episodes: state.recentEpisodes.filter { $0.placeLabel == label })
        }.filter { $0.episodeCount > 0 }
        // The most-established context leads the screen.
        return assessments.max { $0.episodeCount < $1.episodeCount }
    }

    /// Presents the "what changed" card after an agent episode is recorded.
    var pendingLoopOutcome: LoopOutcomePresentation?

    /// The "rule vs. Puffley" transparency card — the AI-necessity beat. Set by the
    /// demo route after running the real pipeline (deterministic verdict + Claude read).
    var pendingReasoningComparison: AgentReasoningComparison?
    /// True while the live read is in flight — the view shows the rule and a waiting
    /// state rather than an empty Claude card.
    var reasoningComparisonIsReading = false

    /// The Minimum Question Policy's single justified question ("what's different
    /// today?"), or nil when Puffley judged it wouldn't change anything.
    var pendingSurpriseQuestion: SurpriseQuestion?
    /// The user's one-tap answer — the delta that changes how Claude reads today.
    var todayDifferentiator: DifferenceFactor?

    /// Consume the "what's different today?" answer: record it, and let it change the
    /// live read (one tap → Claude re-reads today with the new fact). "Nothing
    /// obvious" / skip records nothing and simply closes.
    @MainActor
    func answerSurpriseQuestion(_ factor: DifferenceFactor?) {
        pendingSurpriseQuestion = nil
        guard let factor, factor != .nothingObvious else { todayDifferentiator = nil; return }
        todayDifferentiator = factor
        // The rule-vs-Puffley comparison is a DEBUG demo surface (`-agentRuleCompare`).
        // Recording the differentiator above is the part that matters in a shipped
        // build; re-running the comparison is not, and calling it unguarded is what
        // kept Release from compiling at all.
        #if DEBUG
        Task { await prepareReasoningComparison(factor: factor.rawValue) }
        #endif
    }

    #if DEBUG
    /// Build the rule-vs-Puffley comparison and present it. BOTH the default and the
    /// `heldBack` variant run a REAL live Claude read against a seeded context (the
    /// held-back seed is weighted toward an "easy" day, but whatever Claude actually
    /// returns is shown — never a scripted verdict). If the live call fails, we show a
    /// clearly-labelled SAMPLE (isSample: true) so a canned line can never be mistaken
    /// for a live reading. No hardcoded string is ever presented as live AI.
    @MainActor
    func prepareReasoningComparison(heldBack: Bool = false, factor: String? = nil) async {
        let seed = heldBack ? Self.declineFavourableState() : Self.autonomyDemoState(stage: .trusted)
        recoveryLoop.seedState(seed)
        // The rule needs a prepared plan to "fire" — keep prepared so the contrast holds.
        // A "what's different today?" answer (`factor`) overrides today's read.
        let (context, evidence) = AgentContextBuilder.build(
            signal: .leftSavedWorkRegion, placeLabel: "work",
            preparation: .prepared, preparedMinutes: DelayDuration.standard.minutes,
            state: seed, todayFactorOverride: factor, now: Self.demoLeavingWorkTime())
        // Show the rule's verdict immediately — it is a pure function of the context and
        // needs no network. Waiting for Claude before presenting anything meant 6–16
        // seconds of blank Today screen, which on stage reads as a hang.
        reasoningComparisonIsReading = true
        pendingReasoningComparison = AgentReasoningComparisonBuilder.pending(
            context: context, evidenceCount: evidence.count)
        do {
            let outcome = try await agentClient.propose(context: context, evidence: evidence)
            pendingReasoningComparison = AgentReasoningComparisonBuilder.make(context: context, outcome: outcome)
        } catch {
            pendingReasoningComparison = heldBack ? Self.heldBackSampleFixture() : Self.actedSampleFixture()
        }
        reasoningComparisonIsReading = false
    }

    /// 17:40 today — the hour a person actually leaves work.
    ///
    /// The signal being demonstrated is `leftSavedWorkRegion`, and Claude is given the
    /// local hour so it can weigh whether *this* moment resembles the past ones. Passing
    /// the wall clock meant a rehearsal at 04:00 sent "hour 4" with a work-exit signal,
    /// and Claude — correctly — read the mismatch and hedged: "the very early hour is
    /// different from the afternoon timing of those past moments." Sound reasoning about
    /// a moment that could not happen, because the demo had fabricated it.
    ///
    /// Pinning the hour is not staging the answer. The evidence, the history and the
    /// live call are all unchanged; only the clock is made consistent with the scenario
    /// being shown, so the reasoning is about the scenario rather than about the
    /// rehearsal time. DEBUG-only, like everything on this route.
    static func demoLeavingWorkTime(now: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 17, minute: 40, second: 0, of: now) ?? now
    }

    /// A work history weighted toward "easy" resolved moments, so a live Claude read
    /// is more likely to reason that today doesn't warrant a nudge — but the live
    /// result is always what's shown.
    static func declineFavourableState(now: Date = Date()) -> PersonalRecoveryState {
        var state = PersonalRecoveryState.empty
        func ep(daysAgo: Int, outcome: String) -> EpisodeSummary {
            EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 19,
                           source: "claude", interpretation: "Leaving work preceded a craving.",
                           proposedActionID: "startPreparedPause", accepted: true, outcome: outcome,
                           learningApplied: "", occurredAt: now.addingTimeInterval(Double(-daysAgo) * 86_400),
                           descriptor: "social")
        }
        state.recentEpisodes = (1...6).map { ep(daysAgo: $0, outcome: $0 == 5 ? "vaped" : "passed") }
        state.highRiskContexts = [
            HighRiskContext(placeLabel: "work", startHour: 18, endHour: 20, confidence: .medium,
                            supportingEvidenceIDs: state.recentEpisodes.map { $0.id.uuidString })
        ]
        return state
    }

    /// Offline SAMPLE fallbacks — clearly flagged (isSample: true) so the view badges
    /// them and no canned line is ever mistaken for a live reading.
    static func actedSampleFixture() -> AgentReasoningComparison {
        AgentReasoningComparison(
            placeLabel: "work",
            ruleLine: "You've just left work, and this has been a difficult window before.",
            ruleWouldAct: true,
            claudeRead: "Today's stress echoes the tougher weekday afternoons that sometimes led to a slip, though it's landing earlier than usual.",
            claudeAlternative: "It could also be an ordinary end to the day.",
            supportingCount: 2, contradictingCount: 3, claudeActed: true, isSample: true)
    }

    static func heldBackSampleFixture() -> AgentReasoningComparison {
        AgentReasoningComparison(
            placeLabel: "work",
            ruleLine: "You've just left work, and this has been a difficult window before.",
            ruleWouldAct: true,
            claudeRead: "Today looks more like your easy social evenings, which you've generally gotten through fine.",
            claudeAlternative: nil,
            supportingCount: 0, contradictingCount: 0, claudeActed: false, isSample: true)
    }

    /// Run a LIVE recovery-strategy review: Claude proposes one structured change to
    /// the person's strategy, the existing validator + reducer dispose of it, and the
    /// applied result is surfaced observationally. Fails closed to an honest "couldn't
    /// review just now" no-change — never a canned Claude proposal.
    @MainActor
    func runStrategyReview() async {
        let seed = Self.leavingWorkDemoState()
        recoveryLoop.seedState(seed)
        let packet = StrategyReview.packet(from: seed)
        do {
            let proposal = try await strategyClient.review(packet)
            switch StrategyReview.apply(proposal, to: seed) {
            case .success(let (newState, result)):
                recoveryLoop.seedState(newState)
                pendingStrategyReview = result
            case .failure:
                pendingStrategyReview = StrategyReviewResult(
                    applied: .noChangeInsufficientEvidence(reason: "the evidence wasn't clear enough to act on"),
                    changed: false, provenance: proposal.provenance, uncertainty: proposal.uncertainty,
                    understanding: seed.hypotheses.first?.statement)
            }
        } catch {
            // Offline / error → an honest system no-change, not a fabricated reading.
            pendingStrategyReview = StrategyReviewResult(
                applied: .noChangeInsufficientEvidence(reason: "I couldn't review your recent days just now"),
                changed: false,
                provenance: "I wasn't able to look over your recent days this time.",
                uncertainty: "I'll pick this up next time I can.", understanding: nil)
        }
    }
    #endif

    /// Close the loop for a finished agent-initiated pause: turn its outcome into
    /// an episode, run learning (which updates the shared model or explicitly
    /// doesn't), and surface the "what changed" card. No-op without agent context.
    func finishAgentEpisode(cravingOutcome: CravingOutcome?, now: Date = Date()) {
        guard let record = agentEpisodeContext else { return }
        agentEpisodeContext = nil
        // Carry the craving's OWN extracted trigger as the episode's descriptor, so
        // future cross-evidence reasoning runs on real accumulated categories.
        let descriptor = AgentEpisodeBuilder.descriptor(for: latestCravingTrigger())
        let episode = AgentEpisodeBuilder.episode(from: record, cravingOutcome: cravingOutcome,
                                                  descriptor: descriptor, now: now)
        recoveryLoop.recordEpisode(episode, now: now)
        // A slip is data, not a reset: on a lapse, revise the strategy and show what
        // it changes for tomorrow (the AVE counter). A resisted outcome keeps the
        // existing "what changed" card, unchanged.
        if cravingOutcome == .gaveIn {
            Task { await presentSlipRecovery() }
        } else {
            pendingLoopOutcome = LoopOutcomePresentation()
        }
    }

    /// The most recent craving's terminal outcome (for building the loop episode
    /// when an agent pause finishes). Reads the shared craving store; never mutates.
    func latestCravingOutcome() -> CravingOutcome? {
        latestCraving()?.outcome
    }

    /// The most recent craving's extracted trigger — the real source of an episode's
    /// categorical descriptor. `nil` when none was captured.
    func latestCravingTrigger() -> CravingTrigger? {
        latestCraving()?.triggerCategory
    }

    private func latestCraving() -> Craving? {
        (try? cravingStore?.all())?.max(by: { $0.startedAt < $1.startedAt })
    }

    // MARK: - Real-world sensing → Claude → policy (the upstream half of the loop)

    /// Opt-in for the Real-World Agent — off by default, toggled in Settings.
    var agentOptedIn: Bool {
        get { UserDefaults.standard.bool(forKey: Self.agentOptInKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.agentOptInKey) }
    }
    private static let agentOptInKey = "puffley.agent.optedIn"

    /// The Core Location sensing organ. Backing-optional (`@Observable` ≠ `lazy`).
    private var _workRegionMonitor: WorkRegionMonitor?
    var workRegionMonitor: WorkRegionMonitor {
        if let m = _workRegionMonitor { return m }
        let m = WorkRegionMonitor()
        _workRegionMonitor = m
        return m
    }

    /// The agent's Claude client. Fails closed → the caller runs the deterministic
    /// fallback, so no network dependency can break the craving-support loop.
    private let agentClient: AgentProposalClient = HTTPAgentProposalClient()

    /// The Recovery Strategy client: Claude proposes a structured strategy change,
    /// the existing RecoveryTransitionValidator + reducer dispose of it.
    private let strategyClient: StrategyClient = HTTPStrategyClient()
    /// The result of the latest strategy review, presented observationally.
    var pendingStrategyReview: StrategyReviewResult?

    /// After a slip, the strategy revision presented as "this is data, not a reset."
    var pendingSlipRecovery: StrategyReviewResult?

    /// A lapse becomes evidence, not a reset: revise the strategy from the CURRENT
    /// shared state (which already includes the lapse episode) and present the
    /// slip-recovery surface. Used by the real lapse path AND the demo route.
    @MainActor
    func presentSlipRecovery() async {
        let state = recoveryLoop.currentState
        let packet = StrategyReview.packet(from: state)
        do {
            let proposal = try await strategyClient.review(packet)
            switch StrategyReview.apply(proposal, to: state) {
            case .success(let (newState, result)):
                recoveryLoop.commitRevisedState(newState)
                pendingSlipRecovery = result
            case .failure:
                pendingSlipRecovery = StrategyReviewResult(
                    applied: .noChangeInsufficientEvidence(reason: "not enough to change the plan yet"),
                    changed: false, provenance: proposal.provenance, uncertainty: proposal.uncertainty,
                    understanding: state.hypotheses.first?.statement)
            }
        } catch {
            // Offline → an honest no-change, never a fabricated reading. The core
            // message (a slip isn't a reset) still stands.
            pendingSlipRecovery = StrategyReviewResult(
                applied: .noChangeInsufficientEvidence(reason: "I couldn't review just now — but nothing's undone"),
                changed: false,
                provenance: "I wasn't able to look over the last few days this time.",
                uncertainty: "I'll pick it up next time I can.", understanding: nil)
        }
    }

    /// Wire and start real-world sensing once on launch. Does nothing observable
    /// unless the user opted in AND saved a Work region AND granted location.
    func startAgentSensing() {
        let monitor = workRegionMonitor
        monitor.onLeftWorkRegion = { [weak self] in
            Task { await self?.handleWorkRegionExit() }
        }
        if agentOptedIn { monitor.requestAuthorization() }
        monitor.start()
    }

    /// The single, real region-exit handler — the production path AND the demo path
    /// are this method. A locally-derived `leftSavedWorkRegion` becomes a coarse
    /// context, Claude reasons across the evidence, and the deterministic policy
    /// decides whether a nudge surfaces. Every branch is fail-closed; a failed
    /// Claude call falls back to the deterministic proposal, never to nothing-safe.
    @MainActor
    func handleWorkRegionExit(now: Date = Date()) async {
        let placeLabel = workRegionMonitor.savedRegion?.label ?? "work"
        let state = recoveryLoop.currentState
        // A learned high-risk window for this place means a plan exists to pre-arm.
        let prepared: PreparationStatus =
            state.highRiskContexts.contains { $0.placeLabel == placeLabel } ? .prepared : .unprepared
        let (context, evidence) = AgentContextBuilder.build(
            signal: .leftSavedWorkRegion, placeLabel: placeLabel,
            preparation: prepared,
            preparedMinutes: prepared == .prepared ? DelayDuration.standard.minutes : nil,
            state: state, now: now)

        let permissions = AgentPermissions(
            locationAuthorized: workRegionMonitor.isAuthorizedForAgent,
            agentOptedIn: agentOptedIn, crisisActive: false)

        // Progressive autonomy: how much Puffley has earned in THIS context decides
        // how much the nudge asks vs. does. Deterministic, from real episodes.
        let autonomy = RecoveryAutonomy.assess(
            contextLabel: placeLabel,
            episodes: state.recentEpisodes.filter { $0.placeLabel == placeLabel },
            now: now).stage

        #if DEBUG
        print("[AGENTLOOP] handleWorkRegionExit place=\(placeLabel) prepared=\(prepared) priorCravings=\(context.priorCravingsInContext) evidence=\(evidence.count) today=\(context.todayDescriptor) authorized=\(permissions.locationAuthorized) optedIn=\(permissions.agentOptedIn) claude=\(claudePreferences.claudeEnabled)")
        #endif

        // Claude is built-in — it always reasons when reachable, and fails closed to
        // the deterministic engine when it isn't (offline / timeout / rejected).
        do {
            switch try await agentClient.propose(context: context, evidence: evidence) {
            case .action(let proposal):
                #if DEBUG
                print("[AGENTLOOP] Claude ACTION conf=\(proposal.confidence) support=\(proposal.supportingEvidenceIDs.count) contra=\(proposal.contradictingEvidenceIDs.count) reason=\(proposal.userFacingReason)")
                #endif
                realWorldAgent.evaluate(context: context, proposal: proposal,
                                        permissions: permissions, source: .claude, autonomy: autonomy, now: now)
            case .noAction:
                #if DEBUG
                print("[AGENTLOOP] Claude NO-ACTION → silent")
                #endif
                // Claude reasoned that today doesn't warrant a nudge — respect it,
                // stay silent, and do NOT second-guess with the deterministic fallback.
                realWorldAgent.dismiss()
            }
        } catch {
            #if DEBUG
            print("[AGENTLOOP] Claude FAILED (\(error)) → deterministic fallback")
            #endif
            // Offline / timeout / rejected proposal → deterministic fallback. The
            // agent still behaves, just without Claude's cross-evidence reasoning.
            realWorldAgent.evaluate(context: context, proposal: nil,
                                    permissions: permissions, source: .deterministicFallback,
                                    autonomy: autonomy, now: now)
        }
        #if DEBUG
        print("[AGENTLOOP] result pendingNudge=\(realWorldAgent.pendingNudge != nil)")
        #endif

        // Deliver it to the world, not only to the app.
        //
        // The nudge's premise is that the person has just left work with the phone in a
        // pocket — so a sheet alone meant it was seen whenever the app was next opened,
        // which is exactly when it is no longer useful. The policy has already decided by
        // this point; a suppressed nudge has `pendingNudge == nil` and posts nothing.
        if let nudge = realWorldAgent.pendingNudge {
            // A bare deterministic fallback carries no interpretation, and an empty
            // subtitle would render as a blank line under the body.
            await AgentNudgeNotification.post(
                reason: nudge.reason,
                interpretation: nudge.interpretation.isEmpty ? nil : nudge.interpretation)
        }
    }

    /// Set when the Action Button's "I'm having a craving" shortcut opens the app;
    /// the root view presents the craving flow (the same one the in-app button
    /// opens). Cleared when the flow finishes.
    var pendingActionCraving: ActionCravingRequest?

    /// Consume a pending Action-Button hand-off (set by `ReportCravingIntent` when it
    /// opens the app) and surface the craving flow. Safe to call on every activation
    /// — a no-op when nothing is pending.
    func consumeActionButtonHandoff() {
        if ActionButtonHandoff.consume() { pendingActionCraving = ActionCravingRequest() }
    }

    /// Forwards pre-arm notification taps into `handlePreparedLaunch`. A tiny
    /// `NSObject` because `UNUserNotificationCenterDelegate` requires one.
    /// `@ObservationIgnored` keeps it a plain stored `lazy` property — the
    /// `@Observable` macro otherwise rewrites it into an init accessor that
    /// rejects `lazy` and the `self`-capturing closure.
    @ObservationIgnored
    private lazy var notificationDelegate = PuffleyNotificationDelegate { [weak self] preparationID, minutes in
        self?.handlePreparedLaunch(preparationID: preparationID, minutes: minutes)
    }

    /// Mirrors the live `OnboardingState.isComplete` so the router can react
    /// the moment onboarding finishes, without the flow view knowing about
    /// routing.
    var onboardingDidComplete: Bool {
        if case .onboarding(let state) = destination { return state.isComplete }
        return false
    }

    func start() {
        // Receive pre-arm notification taps (idempotent; safe to set each call).
        UNUserNotificationCenter.current().delegate = notificationDelegate

        guard case .loading = destination else { return }

        #if DEBUG
        // Visual-validation of the Action Button hand-off (no hardware button in
        // the simulator): request it here so `.task`'s consume presents the flow
        // over the resolved screen. -actionCraving
        if ProcessInfo.processInfo.arguments.contains("-actionCraving") { ActionButtonHandoff.request() }
        // On-device Claude connectivity probe (no UI tap needed). Logs the resolved
        // proxy URL, /health reachability, and whether a real /v1/replay call
        // succeeds or falls back — visible via `devicectl device console`. -claudePing
        if ProcessInfo.processInfo.arguments.contains("-claudePing") { Self.claudePing() }
        #endif

        #if DEBUG
        // Visual-validation hook. `simctl` has no tap primitive, so without
        // this the only screen reachable for a screenshot is Welcome — which
        // is how Phase 1's overflow defect survived a green test suite.
        //
        //   xcrun simctl launch <dev> com.puffley.Puffley -onboardingStep pace
        //
        // DEBUG-only and inert unless the argument is passed.
        if let step = Self.debugStepOverride() {
            // With a clinician's plan active, build the REAL state so the step lands on
            // the numbers that plan carries. The preview factory hardcodes a baseline,
            // which silently made this route unable to show — or test — a pre-filled
            // onboarding at all.
            if let plan = DefaultContinuityPlanStore.activePlan() {
                // An in-memory store: this route never completes onboarding for real, and
                // depending on the app's own store being resolved yet is what made this
                // silently fall through to the hardcoded preview.
                let state = OnboardingState(store: store ?? InMemoryOnboardingStore(),
                                            continuityPlan: plan)
                state.jumpForDemo(to: step)
                destination = .onboarding(state)
                return
            }
            // No plan: the existing preview factory, unchanged.
            destination = .onboarding(.preview(step: step, baseline: "60"))
            return
        }
        // Reach any Today state directly for visual validation, without
        // walking onboarding: -todayStatus <empty|normal|nearLimit|atLimit|overLimit>
        if let status = Self.debugTodayStatus() {
            destination = .today(.preview(status: status, canUndo: status != .empty))
            return
        }
        // Reach the Reflection screen directly: -showReflection <normal|offer|reflected>
        if let variant = Self.debugReflectionVariant() {
            destination = .reflection(variant)
            return
        }
        // Reach the Progress screen directly for every data state:
        // -progressScenario <empty|sparse|normal|improving|flat|worsening|previousWeekZero|largeCounts>
        if let scenario = Self.debugProgressScenario() {
            destination = .progress(.preview(scenario))
            return
        }
        // Reach the craving flow directly: -cravingPhase <pickDuration|timing|outcome>
        if let phase = Self.debugCravingPhase() {
            destination = .craving(.preview(phase))
            return
        }
        // Reach the Settings/Export screen directly: -showSettings
        // (`-agentSaved` also seeds an opted-in + saved Work region, to screenshot
        // the agent section's saved state.)
        if ProcessInfo.processInfo.arguments.contains("-showSettings") {
            if ProcessInfo.processInfo.arguments.contains("-agentSaved") {
                agentOptedIn = true
                workRegionMonitor.debugSeedRegion(latitude: 37.7858, longitude: -122.4064, label: "work")
            }
            destination = .settings(Self.debugExportService())
            return
        }
        // Reach the session flow directly: -showSession <idle|active|confirming>
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-showSession"),
           i + 1 < ProcessInfo.processInfo.arguments.count {
            let phase: SessionState.Phase = switch ProcessInfo.processInfo.arguments[i + 1] {
            case "active": .active
            case "confirming": .confirming
            default: .idle
            }
            destination = .sessionDebug(.preview(phase))
            return
        }
        // Reach the adjust-baseline screen directly: -showBaseline
        if ProcessInfo.processInfo.arguments.contains("-showBaseline") {
            destination = .baselineDebug(TaperPlan(anchorValue: 60, anchorDate: Date(),
                                                   weeklyReductionRate: 0.10, floorTarget: 1))
            return
        }
        // Reach the Claude preparation planner result directly (fixture client,
        // consent pre-granted) for visual validation: -showClaudePlan
        if ProcessInfo.processInfo.arguments.contains("-showClaudePlan") {
            destination = .claudePlan(Self.debugClaudePlannerState())
            return
        }
        // Reach the "Your patterns" screen directly over the seeded demo persona
        // (real engine output, not preview fixtures): -personalPatterns
        if ProcessInfo.processInfo.arguments.contains("-personalPatterns") {
            destination = .personalPatterns(Self.debugPersonalPatternsState())
            return
        }
        // Reach a reconstructed Craving Replay directly, offline (fixture provider),
        // for visual validation: -cravingReplay[Sparse|Lapse|Crisis].
        let args = ProcessInfo.processInfo.arguments
        if let kind: DebugReplayFixtures.Kind =
            args.contains("-cravingReplayCrisis") ? .crisis :
            args.contains("-cravingReplaySparse") ? .sparse :
            args.contains("-cravingReplayLapse") ? .lapse :
            args.contains("-cravingReplay") ? .rich : nil {
            destination = .cravingReplay(Self.debugReplayState(kind))
            return
        }
        // Real-World Recovery Agent, end-to-end offline: seed real stores, land on
        // Today, then fire a "left work" signal so the nudge overlays — and its
        // "Start my pause" runs the ACTUAL prepared pause (+ Live Activity).
        // -agentLeavingWork  (optional `-stage learning|assisted|trusted|adaptive`
        // to screenshot how the nudge matures with autonomy; defaults to trusted).
        if ProcessInfo.processInfo.arguments.contains("-agentLeavingWork") {
            seedDemoDataThenResolve()
            let args = ProcessInfo.processInfo.arguments
            let stage: AutonomyStage = {
                guard let i = args.firstIndex(of: "-stage"), i + 1 < args.count,
                      let s = AutonomyStage(rawValue: args[i + 1]) else { return .learning }
                return s
            }()
            realWorldAgent.loadDemoLeavingWork(stage: stage)
            return
        }
        // Exercise the REAL closed-loop finish path: an accepted agent pause that
        // the user resisted → episode → learning → the "what changed" card over
        // Today. Seeds one prior episode so it crosses the evidence threshold.
        // -agentEpisodeFinished
        if ProcessInfo.processInfo.arguments.contains("-agentEpisodeFinished") {
            seedDemoDataThenResolve()
            recoveryLoop.resetForDemo()
            recoveryLoop.recordEpisode(EpisodeSummary(
                sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17, source: "claude",
                interpretation: "Leaving work preceded a craving.", proposedActionID: "startPreparedPause",
                accepted: true, outcome: "passed", learningApplied: "",
                occurredAt: Date().addingTimeInterval(-86_400)))
            agentEpisodeContext = AgentAuditRecord(
                signal: .leftSavedWorkRegion, placeLabel: "work", confidence: .high,
                actionID: .startPreparedPause,
                reason: "You've just left work, and this has been a difficult window before.",
                citedEvidenceIDs: [], decidedAt: Date(), source: .claude)
            finishAgentEpisode(cravingOutcome: .resisted)
            return
        }
        // The LIVE Leaving-Work loop. This seeds DATA ONLY — opt-in, a saved Work
        // region, a prepared window, and two prior episode clusters — then starts
        // the real sensing. It deliberately does NOT present a nudge: the nudge must
        // come from a real region exit (drive it with
        //   xcrun simctl location <dev> set <lat>,<lon>) so the whole chain
        // (Core Location → context → Claude → policy → nudge) runs for real.
        // -seedLeavingWorkDemo
        if ProcessInfo.processInfo.arguments.contains("-seedLeavingWorkDemo") {
            seedDemoDataThenResolve()
            agentOptedIn = true   // Claude is built-in; only the location agent is opt-in.
            recoveryLoop.seedState(Self.leavingWorkDemoState())
            // Stand in for the user having saved their Work region (near the SF
            // coordinate used by the reset-and-run script). simctl drives the exit.
            workRegionMonitor.debugSeedRegion(latitude: 37.7858, longitude: -122.4064, label: "work")
            startAgentSensing()
            // Ask for notifications NOW, seconds before the region exit, rather than
            // letting iOS ask at the moment the nudge posts — where the permission alert
            // lands on top of the nudge that triggered it and reads, on stage, as the app
            // interrupting itself. `simctl privacy grant notifications` is rejected by the
            // simulator, so asking early is the only way to separate the two.
            //
            // In the shipping app this question belongs to the opt-in in Settings, which
            // is where a person turns the location agent on in the first place.
            Task { await AgentNudgeNotification.requestAuthorizationIfNeeded() }
            return
        }
        // Seed a work history that yields a given autonomy stage, to screenshot how
        // the Prepare surface matures. Combine with `-startTabPrepare`.
        // -prepareStage <learning|assisted|trusted|adaptive>
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-prepareStage"),
           i + 1 < ProcessInfo.processInfo.arguments.count,
           let stage = AutonomyStage(rawValue: ProcessInfo.processInfo.arguments[i + 1]) {
            seedDemoDataThenResolve()
            recoveryLoop.seedState(Self.autonomyDemoState(stage: stage))
            return
        }
        // The "rule vs. Puffley" AI-necessity beat: runs the REAL pipeline (the
        // deterministic verdict + a live Claude read) and shows both. `-held`
        // illustrates Claude declining where the rule would have fired.
        // -agentRuleCompare [-held]
        if ProcessInfo.processInfo.arguments.contains("-agentRuleCompare") {
            // Start the live read BEFORE seeding. The seed is a synchronous write of
            // fourteen days of history and the Claude call is 6–11s of network, so
            // doing them in that order simply added the two together — several seconds
            // of a sixty-second demo spent waiting for a database that the request does
            // not depend on. `prepareReasoningComparison` builds its own state from
            // `autonomyDemoState`, so nothing it needs comes from the seed.
            let held = ProcessInfo.processInfo.arguments.contains("-held")
            Task { await prepareReasoningComparison(heldBack: held) }
            seedDemoDataThenResolve()
            return
        }
        // A LIVE recovery-strategy review — Claude proposes a structured strategy
        // change, the deterministic validator + reducer dispose of it. -strategyReview
        if ProcessInfo.processInfo.arguments.contains("-strategyReview") {
            // Network first, seed behind it — see `-agentRuleCompare` above.
            // `runStrategyReview` seeds its own state from `leavingWorkDemoState`.
            Task { await runStrategyReview() }
            seedDemoDataThenResolve()
            return
        }
        // "A slip is data, not a reset": seed a state whose most-recent episode is a
        // lapse, then run the live strategy revision and show the slip-recovery beat.
        // -slipRecovery
        if ProcessInfo.processInfo.arguments.contains("-slipRecovery") {
            // The recovery state IS needed before the call, so it stays first — it is an
            // in-memory assignment. Only the fourteen-day database write moves behind.
            recoveryLoop.seedState(Self.leavingWorkDemoState())
            Task { await presentSlipRecovery() }
            seedDemoDataThenResolve()
            return
        }
        // The Minimum Question Policy: an established-but-mixed pattern → Puffley asks
        // the ONE delta ("what's different today?"). A tap re-reads today live.
        // -whatsDifferent
        if ProcessInfo.processInfo.arguments.contains("-whatsDifferent") {
            seedDemoDataThenResolve()
            let seed = Self.leavingWorkDemoState()
            recoveryLoop.seedState(seed)
            pendingSurpriseQuestion = MinimumQuestionPolicy.question(
                contextLabel: "hard work departures",
                episodes: seed.recentEpisodes.filter { $0.placeLabel == "work" },
                alreadyAnsweredToday: false)
            return
        }
        // Seed a recovery goal so the Learn outcome card can be screenshotted.
        // -goalMode <gradualReduction|zeroByDate|relapsePrevention> (add -startTabLearn)
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-goalMode"),
           i + 1 < ProcessInfo.processInfo.arguments.count,
           let mode = RecoveryGoalMode(rawValue: ProcessInfo.processInfo.arguments[i + 1]) {
            seedDemoDataThenResolve()
            var g = RecoveryGoal(mode: mode)
            if mode == .zeroByDate { g.targetDate = Calendar.current.date(byAdding: .day, value: 21, to: Date()) }
            if mode == .relapsePrevention { g.targetDate = Calendar.current.date(byAdding: .day, value: -9, to: Date()) }
            recoveryGoal = g
            return
        }
        // Reach the UK cessation-support signpost directly. -cessationSupport
        if ProcessInfo.processInfo.arguments.contains("-cessationSupport") {
            destination = .cessationSupport
            return
        }
        // The clinician consultation flow, at whichever step is named.
        // -clinicConsultation [-clinicStage consent|review|clarify|verify|approve|handoff|proof]
        //
        // Every stage past `consent` is seeded from ClinicPreviewFixture — a REAL
        // diarised consultation and a draft whose every quote passes the app's own
        // grounding check — so a screenshot taken here shows what the live path
        // produces rather than a mock-up of it.
        if ProcessInfo.processInfo.arguments.contains("-clinicConsultation") {
            // Open the real store here rather than reading `self.store`: every debug route
            // returns before the normal startup path assigns it, so `self.store` is still
            // nil at this point and passing it would give the session nothing to write to
            // — which is precisely how `-clinicStage active` came to "activate" a plan
            // that changed no behaviour.
            let onboardingStore = try? SwiftDataOnboardingStore(
                container: SwiftDataOnboardingStore.makeDefaultContainer())
            if let onboardingStore { self.store = onboardingStore }
            destination = .clinicConsultation(
                Self.clinicDemoSession(goalStore: recoveryGoalStore,
                                       onboardingStore: onboardingStore))
            return
        }
        // The closed loop made visible: run an episode outcome through learning
        // and show What happened / What Puffley learned / What changes next.
        // -loopEpisode (enough evidence → plan updated) | -loopEpisodeThin (no change).
        if ProcessInfo.processInfo.arguments.contains("-loopEpisode") {
            destination = .loopOutcome(.demo(changed: true))
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-loopEpisodeThin") {
            destination = .loopOutcome(.demo(changed: false))
            return
        }
        // Replay → Learning across days: evidence accrues, the eligibility
        // threshold is crossed, and tomorrow's preparation updates. -replayLearn
        if ProcessInfo.processInfo.arguments.contains("-replayLearn") {
            destination = .loopOutcome(.replayLearnDemo())
            return
        }
        // Preparation consuming the shared model: the "Your rhythm" card shows a
        // window the loop LEARNED (no craving-log window needed) + "This plan
        // changed because…". -sharedWindowCard
        if ProcessInfo.processInfo.arguments.contains("-sharedWindowCard") {
            let rs = RecoveryState.preview(.empty)   // engine alone has no window
            rs.sharedContextProvider = {
                HighRiskContext(placeLabel: "work", startHour: 16, endHour: 18,
                                confidence: .high, supportingEvidenceIDs: ["ep1", "ep2"])
            }
            recoveryState = rs
            destination = .progress(.preview(.normal))
            return
        }
        // Seed a realistic 14-day demo history into the real stores, then run
        // the app normally over it (Risk 10, plan Step 8): -seedDemoData
        if ProcessInfo.processInfo.arguments.contains("-seedDemoData") {
            seedDemoDataThenResolve()
            return
        }
        // Demo convenience (DEBUG only): launch straight into a populated app so
        // there's always something to show — an empty demo build is annoying to
        // present. This is the default *unless* an explicit debug route above
        // already returned, or `-freshOnboarding` is passed to see the real
        // empty first-run flow. Idempotent and non-destructive: `DemoDataSeeder`
        // seeds only when onboarding isn't already complete, so a real run or
        // already-seeded data is left untouched. DEBUG-only — a shipping build
        // never fabricates history.
        if !ProcessInfo.processInfo.arguments.contains("-freshOnboarding") {
            seedDemoDataThenResolve()
            return
        }
        #endif

        do {
            let container = try SwiftDataOnboardingStore.makeDefaultContainer()
            let store = SwiftDataOnboardingStore(container: container)
            self.store = store
            resolve(using: store)
        } catch {
            // Persistence is the whole product here — a taper plan that cannot
            // be stored is not a taper plan. Surfacing this beats silently
            // dropping the user into an onboarding run that cannot be saved.
            destination = .failed("Puffley couldn't open its local storage.")
        }
    }

    /// Decode a Continuity Plan handed over as a `puffley://plan?…` link.
    ///
    /// This does NOT store anything. A link can be sent by anyone — from Messages,
    /// Safari, a calendar invite, a poster — and `onOpenURL` also fires on cold
    /// launch, so writing on open would let one tap silently replace the plan the
    /// patient's actual clinician issued. The plan is held pending until the person
    /// accepts it; declining leaves the existing plan untouched.
    ///
    /// The plan travels inside the URL, so nothing here touches the network.
    func importContinuityPlan(from url: URL) {
        guard url.scheme?.lowercased() == "puffley" else { return }
        do {
            let plan = try ContinuityPlanCode.decode(url.absoluteString)
            guard plan.isActive(now: Date()) else {
                pendingPlanError = .alreadyExpired
                return
            }
            pendingPlan = PendingPlan(plan: plan)
        } catch let error as ContinuityPlanError {
            pendingPlanError = error
        } catch {
            pendingPlanError = .undecodablePayload
        }
    }

    /// The person accepted the plan. Only now is anything written.
    func acceptPendingPlan() {
        guard let pending = pendingPlan else { return }
        if continuityPlanStore == nil {
            continuityPlanStore = (try? SwiftDataContinuityPlanStore(
                container: SwiftDataContinuityPlanStore.makeDefaultContainer()))
                ?? InMemoryContinuityPlanStore()
        }
        do {
            try continuityPlanStore?.replace(with: pending.plan)
            pendingPlan = nil
        } catch {
            // A failed write must never look like acceptance. The plan stays
            // pending so Accept can be tried again rather than silently lost.
            planWriteFailed = true
        }
    }

    func declinePendingPlan() { pendingPlan = nil }
    func dismissPlanError() { pendingPlanError = nil; planWriteFailed = false }

    func refresh() {
        guard let store else { return }
        resolve(using: store)
    }

    #if DEBUG
    /// Reads `-onboardingStep <arrive|intent|baseline|horizon|relief|plan|firstPause>`.
    private static func debugStepOverride() -> OnboardingStep? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-onboardingStep"), i + 1 < args.count else { return nil }
        return switch args[i + 1] {
        case "arrive": .arrive
        case "intent": .intent
        case "baseline": .baseline
        case "horizon": .horizon
        case "relief": .relief
        case "plan": .plan
        case "firstPause": .firstPause
        default: nil
        }
    }

    /// Reads `-todayStatus <empty|normal|nearLimit|atLimit|overLimit>`.
    private static func debugTodayStatus() -> TodayStatus? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-todayStatus"), i + 1 < args.count else { return nil }
        return switch args[i + 1] {
        case "empty": .empty
        case "normal": .normal
        case "nearLimit": .nearLimit
        case "atLimit": .atLimit
        case "overLimit": .overLimit
        default: nil
        }
    }

    /// Reads `-showReflection <normal|offer|reflected>` → a preview ReflectionState.
    private static func debugReflectionVariant() -> ReflectionState? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showReflection"), i + 1 < args.count else { return nil }
        return switch args[i + 1] {
        case "normal": .preview()
        case "offer": .preview(offer: true)
        case "reflected": .preview(alreadyReflected: true)
        default: nil
        }
    }

    /// Reads `-progressScenario <...>` → a preview ProgressState.
    private static func debugProgressScenario() -> ProgressScenario? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-progressScenario"), i + 1 < args.count else { return nil }
        return switch args[i + 1] {
        case "empty": .empty
        case "sparse": .sparse
        case "normal": .normal
        case "improving": .improving
        case "flat": .flat
        case "worsening": .worsening
        case "previousWeekZero": .previousWeekZero
        case "largeCounts": .largeCounts
        default: nil
        }
    }

    /// Reads `-cravingPhase <recommendation|running|outcome|escalation|finalSupport|talkItThrough|closed>`
    /// → a preview CravingState.
    // TODO(orchestrator): finalize craving routing/wiring (real Tiny Action store,
    // moment client, Share Sheet + planner closures). This DEBUG route only needs
    // the phase-name mapping updated to the reworked machine.
    private static func debugCravingPhase() -> CravingState.Phase? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-cravingPhase"), i + 1 < args.count else { return nil }
        return switch args[i + 1] {
        case "recommendation": .recommendation
        case "running": .running
        case "outcome": .outcome
        case "escalation": .escalation
        case "finalSupport": .finalSupport
        case "talkItThrough": .talkItThrough
        case "closed": .closed
        default: nil
        }
    }

    /// A self-contained `ExportService` over in-memory stores seeded with a
    /// little data, so `-showSettings` can drive a real (non-empty) share sheet
    /// on the simulator without a persisted account.
    private static func debugExportService() -> ExportService {
        let onboarding = InMemoryOnboardingStore()
        let puffs = InMemoryPuffStore()
        let targets = InMemoryDailyTargetStore()
        let cravings = InMemoryCravingStore()
        let now = Date()
        let plan = TaperPlan(anchorValue: 60, anchorDate: now, weeklyReductionRate: 0.10, floorTarget: 5)
        try? onboarding.save(plan: plan, baseline: 60, pace: .steady)
        try? onboarding.markComplete()
        try? puffs.append(PuffEntry(timestamp: now, count: 1, isEstimate: false))
        try? puffs.append(PuffEntry(timestamp: now, count: 5, isEstimate: true))
        try? targets.upsert(DailyTargetRecord(date: now, value: 20, source: .curveMaterialised), calendar: .current)
        try? cravings.append(Craving(timestamp: now, delayMinutes: 5, startedAt: now,
                                     endedAt: now.addingTimeInterval(300), outcome: .resisted))
        return ExportService(onboardingStore: onboarding, puffStore: puffs,
                             targetStore: targets, cravingStore: cravings)
    }

    /// A ready-to-render Claude planner over a synthetic established insight,
    /// using the deterministic fixture client with consent pre-granted, so
    /// `-showClaudePlan` lands straight on the result for a screenshot. Every
    /// number is derivable from the insight; the `.fixture` source shows the
    /// subtle "example" marker.
    private static func debugClaudePlannerState() -> ClaudePlannerState {
        let insight = RecoveryInsight(
            riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 44, distinctDays: 9, runnerUpCount: 12),
            confidence: .established, loggingConsistency: .stable, dataState: .sufficient,
            comparison: PreparednessComparison(preparedResisted: 6, preparedTotal: 8,
                                               unpreparedResisted: 9, unpreparedTotal: 20),
            evidence: InsightEvidence(totalEvents: 96, observationSpanDays: 14, loggedDays: 13,
                                      bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 44, 7, 4, 1], bucketHours: 2))
        return ClaudePlannerState(insight: insight, defaultDelay: .five,
                                  client: FixtureClaudePlannerClient(),
                                  preferences: InMemoryClaudePreferences(claudeEnabled: true),
                                  cache: InMemoryClaudePlanCache(), source: .fixture)
    }

    /// A "Your patterns" state over an in-memory craving store seeded with the demo
    /// persona, so `-personalPatterns` lands on REAL engine findings (not preview
    /// fixtures) for a screenshot. Deterministic synthesis — reliable offline.
    private static func debugPersonalPatternsState() -> PersonalPatternsState {
        let cravings = InMemoryCravingStore()
        DemoDataSeeder.seedIfRequested(onboarding: InMemoryOnboardingStore(),
                                       puffs: InMemoryPuffStore(),
                                       targets: InMemoryDailyTargetStore(),
                                       cravings: cravings)
        let state = PersonalPatternsState(cravingStore: cravings,
                                          synthesis: DeterministicPatternsSynthesis())
        state.load()
        return state
    }

    /// A replay parked over a fixture (Claude-augmented lead-up assembled offline), so
    /// `-cravingReplay*` lands on a real reconstruction incl. the crisis screen — no
    /// network, no proxy (craving-replay §10).
    private static func debugReplayState(_ kind: DebugReplayFixtures.Kind) -> ReplayState {
        let state = ReplayState(input: DebugReplayFixtures.input(kind),
                                provider: FixtureReplayProvider(replay: DebugReplayFixtures.replay(kind)),
                                canPrepareEarlier: { true })
        state.load()
        return state
    }

    /// The clinician consultation, opened at whichever step `-clinicStage` names.
    ///
    /// `consent` and `recording` get a bare session and take the real path — including
    /// the real microphone. Every later stage is seeded from `ClinicPreviewFixture`,
    /// whose transcript is genuine Scribe output and whose draft passes the app's own
    /// grounding check, so these screens show what the live pipeline produces.
    static func clinicDemoSession(goalStore: RecoveryGoalStore? = nil,
                                  onboardingStore: OnboardingStore? = nil) -> ClinicSessionState {
        let stage = ProcessInfo.processInfo.arguments.firstIndex(of: "-clinicStage")
            .flatMap { index -> String? in
                let next = index + 1
                return next < ProcessInfo.processInfo.arguments.count
                    ? ProcessInfo.processInfo.arguments[next] : nil
            } ?? "consent"

        // Real stores here too. `-clinicStage active` is the route used to check that a
        // plan actually changes the app, and a session with no stores could only ever
        // prove that it does not.
        let session = ClinicSessionState(clinicianName: "Dr Amara Chen",
                                         goalStore: goalStore,
                                         onboardingStore: onboardingStore)
        session.patientFirstName = "Sam"

        switch stage {
        case "clarify":
            session.seed(.clarifying(ClinicPreviewFixture.clarificationQuestions), draft: nil)
        case "review":
            // The messy draft on purpose: an edited item, a removed one, and a live
            // uncertainty note. A pristine draft would only show the easy case.
            session.seed(.review, draft: ClinicPreviewFixture.messyDraft())
        case "unattributed":
            // The one-voice recording: real quotes, no speaker on any of them, and the
            // approval held until the clinician vouches for it.
            session.seed(.review, draft: ClinicPreviewFixture.unattributedDraft())
        case "verify":
            session.seed(.patientVerification, draft: ClinicPreviewFixture.draft())
        case "approve":
            session.seed(.clinicianApproval, draft: ClinicPreviewFixture.messyDraft(), patientVerified: true)
        case "active":
            // The real same-device ending: approve for real, so the plan is genuinely
            // written to this device's store and the screen states a fact rather than
            // a fixture. `-clinicStage handoff` still shows the QR-first variant.
            session.seed(.clinicianApproval, draft: ClinicPreviewFixture.draft(), patientVerified: true)
            session.clinicianApproves()
        case "handoff", "proof":
            let draft = ClinicPreviewFixture.draft()
            // Rendered through the real renderer and encoded by the real transport, so
            // the QR on screen is a plan the patient app can actually import.
            if let plan = try? ContinuityPlanRendering.render(draft),
               let code = try? ContinuityPlanRendering.code(for: plan) {
                session.seed(.handoff(plan, code: code), draft: draft, patientVerified: true)
            } else {
                session.seed(.review, draft: draft)
            }
        default:
            break   // `consent` — the real flow, from the top.
        }
        return session
    }

    /// The seeded shared state behind the live Leaving-Work demo: two prior episode
    /// clusters in the "work" context — a lapse-prone *mental-exhaustion* cluster
    /// (most recent, so it sets today's descriptor) and an always-resisted *social*
    /// cluster — plus a learned high-risk window (so a prepared plan exists). This
    /// is the data Claude reasons across; the agent path reads it for real.
    static func leavingWorkDemoState(now: Date = Date()) -> PersonalRecoveryState {
        var state = PersonalRecoveryState.empty
        func ep(daysAgo: Int, hour: Int, descriptor: String, outcome: String) -> EpisodeSummary {
            EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: hour,
                           source: "claude", interpretation: "Leaving work preceded a craving.",
                           proposedActionID: "startPreparedPause", accepted: true, outcome: outcome,
                           learningApplied: "", occurredAt: now.addingTimeInterval(Double(-daysAgo) * 86_400),
                           descriptor: descriptor)
        }
        // Descriptors are real CravingTrigger categories (the same ones the craving
        // flow extracts and now records), so the demo mirrors production data — a
        // lapse-prone "stress" cluster after work vs. an always-resisted "social" one.
        state.recentEpisodes = [
            ep(daysAgo: 1, hour: 17, descriptor: "stress", outcome: "vaped"),
            ep(daysAgo: 3, hour: 17, descriptor: "stress", outcome: "vaped"),
            ep(daysAgo: 8, hour: 16, descriptor: "stress", outcome: "passed"),
            ep(daysAgo: 6, hour: 19, descriptor: "social", outcome: "passed"),
            ep(daysAgo: 13, hour: 20, descriptor: "social", outcome: "passed"),
        ]
        state.highRiskContexts = [
            HighRiskContext(placeLabel: "work", startHour: 16, endHour: 18, confidence: .medium,
                            supportingEvidenceIDs: state.recentEpisodes.map { $0.id.uuidString })
        ]
        return state
    }

    /// A work history engineered to land on a given autonomy stage, so the Prepare
    /// surface's maturation can be screenshotted. Real `RecoveryAutonomy.assess` reads it.
    static func autonomyDemoState(stage: AutonomyStage, now: Date = Date()) -> PersonalRecoveryState {
        var state = PersonalRecoveryState.empty
        func ep(daysAgo: Int, outcome: String) -> EpisodeSummary {
            EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17,
                           source: "claude", interpretation: "Leaving work preceded a craving.",
                           proposedActionID: "startPreparedPause", accepted: true, outcome: outcome,
                           learningApplied: "", occurredAt: now.addingTimeInterval(Double(-daysAgo) * 86_400),
                           descriptor: "stress")
        }
        switch stage {
        case .learning:
            state.recentEpisodes = [ep(daysAgo: 1, outcome: "passed")]
        case .assisted:
            state.recentEpisodes = [ep(daysAgo: 1, outcome: "passed"), ep(daysAgo: 3, outcome: "vaped"),
                                    ep(daysAgo: 5, outcome: "passed")]
        case .trusted:
            state.recentEpisodes = (1...6).map { ep(daysAgo: $0, outcome: $0 == 6 ? "vaped" : "passed") }
        case .adaptive:
            var eps = (2...6).map { ep(daysAgo: $0, outcome: "passed") }
            eps.insert(ep(daysAgo: 0, outcome: "vaped"), at: 0)
            state.recentEpisodes = eps
        }
        state.highRiskContexts = [
            HighRiskContext(placeLabel: "work", startHour: 16, endHour: 18, confidence: .medium,
                            supportingEvidenceIDs: state.recentEpisodes.map { $0.id.uuidString })
        ]
        return state
    }

    /// On-device Claude connectivity probe (DEBUG, `-claudePing`). Logs the resolved
    /// proxy URL + secret presence, `/health` reachability, and whether a real
    /// `/v1/replay` call reaches Claude (`source == .claude`) or falls back
    /// (`source == .onDevice`). Read with `xcrun devicectl device console`.
    private static func claudePing() {
        let url = ClaudeProxyConfig.baseURL()
        let hasSecret = ClaudeProxyConfig.proxySecret() != nil
        NSLog("PUFFLEY_PING start baseURL=%@ hasSecret=%@", url.absoluteString, hasSecret ? "yes" : "no")
        Task {
            do {
                let (data, resp) = try await URLSession.shared.data(for: URLRequest(url: url.appendingPathComponent("health")))
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                NSLog("PUFFLEY_PING health status=%d body=%@", code, String(data: data, encoding: .utf8) ?? "")
            } catch {
                NSLog("PUFFLEY_PING health ERROR=%@", String(describing: error))
            }
            let replay = await HTTPReplayProvider().replay(for: DebugReplayFixtures.input(.rich),
                                                           now: Date(), calendar: .current)
            NSLog("PUFFLEY_PING replay source=%@ events=%d", replay.source.rawValue, replay.events.count)

            // Fire the EXACT planner client "Prepare with Claude" uses, to see if it
            // sends the secret (200) or drops it (401) — the proxy log shows the result.
            NSLog("PUFFLEY_PING secretLen=%d", ClaudeProxyConfig.proxySecret()?.count ?? -1)
            let packet = PreparationEvidencePacket(
                schemaVersion: 1, timeWindowLabel: "4-6 PM", startHourLocal: 16, endHourLocal: 18,
                totalRiskEvents: 120, topBucketCount: 44, runnerUpBucketCount: 12,
                observationDays: 14, distinctTopBucketDays: 9, confidence: .established,
                loggingConsistency: .stable, currentDelayOptionsMinutes: [2, 5, 10, 15],
                selectedDefaultDelayMinutes: 5,
                allowedReplacementActions: [AllowedAction(id: "cold-drink", label: "Have a cold drink")],
                allowedEnvironmentalActions: [AllowedAction(id: "move-vape", label: "Put your vape away")],
                preparednessComparison: nil)
            do {
                _ = try await HTTPClaudePlannerClient().plan(for: packet)
                NSLog("PUFFLEY_PING planner OK")
            } catch {
                NSLog("PUFFLEY_PING planner ERROR=%@", String(describing: error))
            }
        }
    }

    /// Opens the real SwiftData stores, seeds a 14-day demo history into them
    /// (once per install), and resolves the app over that seeded data.
    private func seedDemoDataThenResolve() {
        do {
            let onboardingStore = SwiftDataOnboardingStore(container: try SwiftDataOnboardingStore.makeDefaultContainer())
            let puffStore = try SwiftDataPuffStore(container: SwiftDataPuffStore.makeDefaultContainer())
            let targetStore = try SwiftDataDailyTargetStore(container: SwiftDataDailyTargetStore.makeDefaultContainer())
            let cravingStore = try SwiftDataCravingStore(container: SwiftDataCravingStore.makeDefaultContainer())
            DemoDataSeeder.seedIfRequested(onboarding: onboardingStore, puffs: puffStore,
                                           targets: targetStore, cravings: cravingStore)

            // Resolve over THESE SAME store instances rather than calling
            // resolve(using:), which would open a second ModelContainer per
            // store file over the ones still held here — SwiftData rejects two
            // live containers on the same store URL.
            self.store = onboardingStore
            guard try onboardingStore.loadIsComplete(), let plan = try onboardingStore.loadPlan() else {
                destination = .failed("Puffley couldn't read your saved plan.")
                return
            }
            self.puffStore = puffStore
            self.targetStore = targetStore
            self.currentPlan = plan
            self.cravingStore = cravingStore
            self.sessionStore = try SwiftDataVapeSessionStore(container: SwiftDataVapeSessionStore.makeDefaultContainer())
            openRecoveryStores()
            if ProcessInfo.processInfo.arguments.contains("-seedToProgress"),
               let progress = makeProgressState() {
                destination = .progress(progress)
                return
            }
            destination = .today(TodayState(store: puffStore, plan: plan, targetStore: targetStore))
        } catch {
            destination = .failed("Puffley couldn't open its local storage.")
        }
    }
    #endif

    private func resolve(using store: OnboardingStore) {
        do {
            guard try store.loadIsComplete() else {
                // A clinician's plan pre-fills the numbers; the patient still confirms
                // them. With no plan this is exactly the onboarding it always was.
                destination = .onboarding(
                    OnboardingState(store: store,
                                    continuityPlan: DefaultContinuityPlanStore.activePlan()))
                return
            }
            // Completed onboarding → Today. The plan comes from onboarding
            // storage; puff entries live in their own SwiftData container.
            guard let plan = try store.loadPlan() else {
                destination = .failed("Puffley couldn't read your saved plan.")
                return
            }
            let puffStore = try SwiftDataPuffStore(container: SwiftDataPuffStore.makeDefaultContainer())
            let targetStore = try SwiftDataDailyTargetStore(container: SwiftDataDailyTargetStore.makeDefaultContainer())
            self.puffStore = puffStore
            self.targetStore = targetStore
            self.currentPlan = plan
            self.cravingStore = try SwiftDataCravingStore(container: SwiftDataCravingStore.makeDefaultContainer())
            let sessionStore = try SwiftDataVapeSessionStore(container: SwiftDataVapeSessionStore.makeDefaultContainer())
            self.sessionStore = sessionStore
            openRecoveryStores()
            // Lazily close any session left open across a previous run / midnight
            // (contract §1) before the UI reads it. Best-effort; never blocks launch.
            try? SessionService(sessionStore: sessionStore, puffStore: puffStore).recoverStaleSessions(calendar: .current)
            destination = .today(TodayState(store: puffStore, plan: plan, targetStore: targetStore))
        } catch {
            destination = .failed("Puffley couldn't read your saved plan.")
        }
    }

    /// Builds a Reflection state over the SAME shared stores Today uses, so a
    /// submitted or accepted target is visible when Today next resolves.
    func makeReflectionState() -> ReflectionState? {
        guard let store, let puffStore, let targetStore, let currentPlan else { return nil }
        return ReflectionState(plan: currentPlan, puffStore: puffStore,
                               targetStore: targetStore, planStore: store)
    }

    /// Builds a Progress state over the SAME shared stores, so the chart
    /// reflects real logged puffs and reflection overrides. Read-only.
    func makeProgressState() -> ProgressState? {
        guard let puffStore, let targetStore, let currentPlan else { return nil }
        return ProgressState(puffStore: puffStore, targetStore: targetStore, plan: currentPlan,
                             cravingStore: cravingStore)
    }

    /// Builds the session flow over the shared puff + session stores, so puffs
    /// logged in a session are the SAME `PuffEntry` records Today/Progress read
    /// (contract §1 — no double-count).
    func makeSessionState() -> SessionState? {
        guard let puffStore, let sessionStore else { return nil }
        return SessionState(sessionService: SessionService(sessionStore: sessionStore, puffStore: puffStore),
                            puffLoggingService: PuffLoggingService(puffStore: puffStore, sessionStore: sessionStore))
    }

    /// Adjust-baseline commit (contract §6): re-anchors to tomorrow with the new
    /// baseline, preserving history, then refreshes so Today/Progress pick it up.
    func adjustBaseline(to newBaseline: Int) {
        guard let store, let currentPlan else { return }
        let revised = AdjustBaseline.revisedPlan(current: currentPlan, newBaseline: newBaseline, now: Date())
        try? store.updatePlan(revised)
        self.currentPlan = revised
        refresh()
    }

    /// The personal-patterns synthesis provider: Claude (which itself falls back to
    /// the deterministic overview) only with consent; otherwise deterministic — the
    /// engine's own findings are never sent without consent.
    private func makePatternsSynthesis() -> PatternsSynthesisProvider {
        var deterministic = !claudePreferences.claudeEnabled
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-claudeFixture") { deterministic = true }
        #endif
        return deterministic ? DeterministicPatternsSynthesis() : HTTPPatternsSynthesisProvider()
    }

    /// Builds the "Your patterns" read model over the shared craving store. `nil`
    /// until the stores are open.
    func makePatternsState() -> PersonalPatternsState? {
        guard let cravingStore else { return nil }
        return PersonalPatternsState(cravingStore: cravingStore, synthesis: makePatternsSynthesis())
    }

    /// Builds the Recovery Passport from the same engines the rest of Learn reads.
    /// Pure assembly — every number is counted by `PassportBuilder` from these
    /// inputs, and nothing here computes or rounds one.
    ///
    /// `firstLoggedDay` is the taper plan's `anchorDate`: the day this person set
    /// Puffley up, which is what "days in" means to them. Deliberately NOT derived
    /// from `ProgressReport` — that window is only 14 days, so "25 days in" would
    /// silently cap at 14 with no test able to catch it. `PuffStore` exposes no
    /// all-entries accessor to take a true first-logged timestamp from; if one is
    /// added later, prefer it and this comment becomes the reason why.
    func makePassportSnapshot(progress: ProgressReport, now: Date = Date()) -> PassportSnapshot? {
        guard let cravingStore else { return nil }
        let cravings = (try? cravingStore.all()) ?? []
        return PassportBuilder.snapshot(
            goal: recoveryGoal,
            progress: progress,
            cravings: cravings,
            patterns: PersonalPatternsEngine.report(cravings: cravings, now: now),
            firstLoggedDay: currentPlan?.anchorDate,
            plan: DefaultContinuityPlanStore.activePlan(now: now),
            now: now)
    }

    /// Builds a fresh craving flow over the shared craving store and the real
    /// notification scheduler. Each "I'm having a craving" tap starts a new one.
    /// Wires the real Tiny Action store, the consent-gated "Talk it through"
    /// client, and the close screen's "Prepare for tomorrow?" planner route.
    func makeCravingState() -> CravingState? {
        guard let cravingStore else { return nil }
        return CravingState(store: cravingStore, notifications: notifications,
                            tinyActionStore: tinyActionStore, momentClient: makeMomentClient(),
                            onPrepareForTomorrow: { [weak self] in self?.recoveryState?.accept() },
                            canPrepareForTomorrow: { [weak self] in self?.recoveryState?.insight.riskWindow != nil },
                            understandingProvider: makeUnderstandingProvider(),
                            replayProvider: makeReplayProvider())
    }

    // MARK: - Recovery (recovery-engine phase)

    /// Opens the preparation store and builds the one shared `RecoveryState`
    /// over the SAME puff/craving stores the rest of the app uses, so the
    /// insight reflects real logged data. Best-effort: a store that fails to
    /// open simply leaves the recovery surface absent (the taper flow is
    /// unaffected).
    private func openRecoveryStores() {
        guard recoveryState == nil, let puffStore, let cravingStore else { return }
        if preparationStore == nil, let container = try? SwiftDataPreparationStore.makeDefaultContainer() {
            preparationStore = SwiftDataPreparationStore(container: container)
        }
        guard let preparationStore else { return }
        let state = RecoveryState(puffStore: puffStore, cravingStore: cravingStore,
                                  preferences: recoveryPreferences,
                                  preparationStore: preparationStore,
                                  scheduler: preparationScheduler)
        // Close the loop into Preparation: the recovery surface reads the shared
        // model's strongest learned high-risk context, so a window the agent loop
        // learned pre-arms the pause even before the craving log alone would.
        state.sharedContextProvider = { [weak self] in
            self?.recoveryLoop.currentState.highRiskContexts
                .filter { $0.confidence >= PreparationPlanner.minimumConfidence }
                .max(by: { $0.confidence < $1.confidence })
        }
        recoveryState = state
    }

    /// A pre-arm notification was tapped: mark that preparation launched (for the
    /// prepared-vs-unprepared measurement) and surface a pre-filled, one-tap
    /// delay. The delay still only begins when the user taps start — nothing
    /// auto-runs (recovery-engine contract §0).
    private func handlePreparedLaunch(preparationID: UUID, minutes: Int) {
        if let preparationStore,
           let all = try? preparationStore.all(),
           var prep = all.first(where: { $0.id == preparationID }) {
            prep.state = .launched
            try? preparationStore.update(prep)
        }
        let duration = DelayDuration(rawValue: minutes) ?? .standard
        pendingPreparedLaunch = PreparedLaunchRequest(minutes: duration.minutes)
    }

    /// Builds a craving flow pre-filled from a pre-arm: `startedFromPreparation`
    /// stamps the resulting craving `wasPrepared` (contract §6) and the tapped
    /// duration is preset.
    func makePreparedCravingState(minutes: Int) -> CravingState? {
        guard let cravingStore else { return nil }
        let preset = DelayDuration(rawValue: minutes) ?? .standard
        return CravingState(store: cravingStore, notifications: notifications,
                            startedFromPreparation: true, presetDuration: preset,
                            tinyActionStore: tinyActionStore, momentClient: makeMomentClient(),
                            onPrepareForTomorrow: { [weak self] in self?.recoveryState?.accept() },
                            canPrepareForTomorrow: { [weak self] in self?.recoveryState?.insight.riskWindow != nil },
                            understandingProvider: makeUnderstandingProvider(),
                            replayProvider: makeReplayProvider())
    }

    /// Builds the export service over the SAME four shared stores the app is
    /// already using, so an export reflects exactly what is on screen (Phase 7).
    /// Read-only — the service never mutates a store.
    func makeExportService() -> ExportService? {
        guard let store, let puffStore, let targetStore, let cravingStore else { return nil }
        return ExportService(onboardingStore: store, puffStore: puffStore,
                             targetStore: targetStore, cravingStore: cravingStore)
    }

    /// The live plan, for the Settings "Adjust baseline" before/after preview.
    var settingsPlan: TaperPlan? { currentPlan }
}

/// Identifies a pending pre-arm launch so `.fullScreenCover(item:)` can present
/// the pre-filled delay once (recovery-engine contract §0, §5).
struct PreparedLaunchRequest: Identifiable {
    let id = UUID()
    let minutes: Int
}

/// Identifies a pending "what changed" card so `.fullScreenCover(item:)` presents
/// the closed-loop outcome once after an agent episode is recorded.
struct LoopOutcomePresentation: Identifiable {
    let id = UUID()
}

/// Identifies a pending Action-Button craving so `.fullScreenCover(item:)` presents
/// the craving flow once when the shortcut opens the app.
struct ActionCravingRequest: Identifiable {
    let id = UUID()
}

/// Bridges `UNUserNotificationCenterDelegate` (which must be an `NSObject`) to a
/// closure, so a tapped pre-arm reminder routes into `RootRouter`. Only pre-arm
/// notifications (identifier prefixed by the scheduler's prefix) are forwarded;
/// the existing craving-completion notifications are ignored here and keep their
/// default "open the app" behaviour.
final class PuffleyNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private let onPrearmTapped: @Sendable @MainActor (UUID, Int) -> Void

    init(onPrearmTapped: @escaping @Sendable @MainActor (UUID, Int) -> Void) {
        self.onPrearmTapped = onPrearmTapped
    }

    /// Show pre-arm reminders even when Puffley is foregrounded, so the user
    /// still gets the cue at their window.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        guard request.identifier.hasPrefix(UserNotificationPreparationScheduler.identifierPrefix) else { return }
        let info = request.content.userInfo
        guard let idString = info[UserNotificationPreparationScheduler.preparationIDKey] as? String,
              let preparationID = UUID(uuidString: idString) else { return }
        let minutes = (info[UserNotificationPreparationScheduler.durationMinutesKey] as? Int)
            ?? DelayDuration.standard.minutes
        // Copy the callback to a local so the delegate's `self` is never sent
        // across isolation; the @MainActor closure hops on its own.
        let callback = onPrearmTapped
        await callback(preparationID, minutes)
    }
}

/// Wraps the Today screen with the entry into Reflection (Phase 4). Owned by
/// the orchestrator: navigation between the two Phase-3/Phase-4 surfaces is an
/// integration concern, not something either feature screen owns. Presents
/// Reflection as a sheet and refreshes Today on dismissal so a reflected target
/// is reflected immediately.
/// Post-onboarding root: the Today · Progress tab bar (Settings deferred).
/// Owned by the orchestrator — the tab structure is an integration concern.
/// Progress is built once and refreshed each time its tab appears, so it
/// reflects puffs logged and reflections made on the Today tab.
/// The primary loop surfaces. Named so the app can carry a person *forward* along
/// the loop (e.g. a completed episode's "what changed" card → the Prepare surface),
/// instead of dead-ending on "Done".
/// The three surfaces of the recovery loop, made navigable: **Now** (act in the
/// present), **Prepare** (get ready for the next hard window and set tomorrow's
/// plan), **Learn** (observe what's actually working). Settings is chrome, reached
/// from the gear on Now — it isn't a loop stage, so it isn't a primary tab.
enum RootTab: Hashable { case now, prepare, learn }

struct RootTabView: View {
    @Binding var selectedTab: RootTab
    let today: TodayState
    let makeProgress: () -> ProgressState?
    let makeReflection: () -> ReflectionState?
    let makeCraving: () -> CravingState?
    let makeExport: () -> ExportService?
    let currentPlan: TaperPlan?
    let onAdjustBaseline: (Int) -> Void
    let makeSession: () -> SessionState?
    /// Lets Settings customise which "Other options" appear during a craving.
    let makeCravingOptions: () -> CravingOptionsState?
    /// Builds the consultation session with the app's real voice and real stores, so
    /// approving a plan changes the app's behaviour and not just its wording. `nil`
    /// leaves Settings' own store-less default, which is the previews' case.
    var makeClinicSession: (() -> ClinicSessionState)?
    let onReflected: () -> Void
    // Recovery surface (recovery-engine contract §9): one shared state backs the
    // Progress card and the Settings mode picker. Absent (`nil`) when its store
    // couldn't open — the rest of the app is unchanged.
    let recovery: RecoveryState?
    let recoveryPreferences: RecoveryPreferences
    // Claude preparation planner (claude-planner-api-contract §9). The card's
    // "Prepare with Claude" entry presents the planner; a Settings section carries
    // the consent toggle + saved-plan deletion.
    let makeClaudePlanner: () -> ClaudePlannerState?
    /// The "Your patterns" read model (personal-patterns §8), presented from Progress.
    let makePatterns: () -> PersonalPatternsState?
    /// Builds the Recovery Passport for the given Progress report. Injected because
    /// the snapshot needs the craving store, which lives on the orchestrator.
    /// `nil` omits the pass and leaves Learn exactly as it was.
    var makePassport: ((ProgressReport) -> PassportSnapshot?)? = nil
    let claudePreferences: ClaudePreferences
    let onDeleteClaudePlan: () -> Void
    /// The Real-World Agent's Settings controls (opt-in + saved Work region), built
    /// by the orchestrator. `nil` leaves Settings unchanged.
    var agentSection: AnyView? = nil
    /// The strongest context's autonomy, for the Prepare surface's evolution.
    var autonomy: AutonomyAssessment? = nil
    /// The user's recovery goal (bound to the router). Drives the Settings picker
    /// and the one honest outcome metric on Learn. Defaults to gradual reduction.
    var goal: Binding<RecoveryGoal> = .constant(RecoveryGoal())

    /// Presents the UK cessation-support signpost (from Settings / the goal card).
    @State private var showingCessationSupport = false

    @State private var progress: ProgressState?

    /// Presents the manual "start a delay now" escape hatch from the recovery
    /// card (Minimal mode / learning state). This is a normal, *unprepared*
    /// delay — distinct from the pre-arm launch handled at the app root.
    private struct CravingPresentation: Identifiable { let id = UUID(); let state: CravingState }
    @State private var recoveryCraving: CravingPresentation?

    private struct ClaudePlannerPresentation: Identifiable { let id = UUID(); let state: ClaudePlannerState }
    @State private var claudePlanner: ClaudePlannerPresentation?

    private struct PatternsPresentation: Identifiable { let id = UUID(); let state: PersonalPatternsState }
    @State private var patterns: PatternsPresentation?

    // Reflection now lives on Prepare — it sets tomorrow's number, a forward act.
    private struct ReflectionPresentation: Identifiable { let id = UUID(); let state: ReflectionState }
    @State private var reflection: ReflectionPresentation?

    var body: some View {
        TabView(selection: $selectedTab) {
            // NOW — the present moment: today's number, log a puff, "I'm having a
            // craving". Settings is the gear here (chrome, not a loop stage).
            TodayContainerView(today: today, makeCraving: makeCraving,
                               settings: AnyView(settingsView))
                .tabItem { Label("Now", systemImage: "smallcircle.filled.circle") }
                .tag(RootTab.now)

            // PREPARE — get ready for the next hard window: the risk window / pre-arm,
            // Prepare-with-Claude, and the reflection that sets tomorrow's number.
            // This is where the loop's "See tomorrow's plan" continuation lands.
            NavigationStack {
                PrepareView(
                    recoveryHeader: recoveryHeader,
                    onReflect: { if let s = makeReflection() { reflection = ReflectionPresentation(state: s) } },
                    autonomy: autonomy)
                    .onAppear { recovery?.refresh() }
            }
            .sheet(item: $reflection, onDismiss: onReflected) { p in
                ReflectionView(state: p.state)
            }
            .fullScreenCover(item: $recoveryCraving) { p in
                CravingFlowView(state: p.state)
                    .onChange(of: p.state.isFinished) { _, finished in
                        if finished {
                            recoveryCraving = nil
                            recovery?.refresh()
                            progress?.refresh()
                        }
                    }
            }
            .sheet(item: $claudePlanner) { p in
                PrepareWithClaudeContainer(
                    state: p.state,
                    onPrepareReminder: {          // route to the existing consented pre-arm
                        recovery?.accept()
                        claudePlanner = nil
                    },
                    onStartDelay: {               // the always-available manual delay
                        claudePlanner = nil
                        if let s = makeCraving() { recoveryCraving = CravingPresentation(state: s) }
                    },
                    onDismiss: { claudePlanner = nil })
            }
            .tabItem { Label("Prepare", systemImage: "shield.lefthalf.filled") }
            .tag(RootTab.prepare)

            // LEARN — the retrospective: the charts ("Am I vaping less?") and the
            // "Your patterns" read model. What Puffley has actually observed.
            NavigationStack {
                Group {
                    if let progress {
                        ProgressView(state: progress,
                                     recoveryHeader: AnyView(learnHeader(progress)),
                                     continuityPlan: DefaultContinuityPlanStore.activePlan(),
                                     footer: AnyView(cessationSignpost))
                            .onAppear { progress.refresh() }
                    } else {
                        ProgressView(state: .preview(.empty))
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Your patterns") {
                            if let s = makePatterns() { patterns = PatternsPresentation(state: s) }
                        }
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.primary)
                    }
                }
            }
            .sheet(isPresented: $showingCessationSupport) {
                CessationSupportView(onClose: { showingCessationSupport = false })
            }
            .sheet(item: $patterns) { p in
                NavigationStack {
                    PersonalPatternsView(state: p.state)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Done") { patterns = nil }
                            }
                        }
                }
            }
            .tabItem { Label("Learn", systemImage: "chart.xyaxis.line") }
            .tag(RootTab.learn)
        }
        .tint(Palette.primary)
        .task { if progress == nil { progress = makeProgress() } }
    }

    /// The Settings surface, presented from the gear on Now. Built here so it keeps
    /// the same dependencies (export, baseline, recovery mode, Claude consent) it
    /// had as a tab.
    private var settingsView: some View {
        SettingsView(makeExport: makeExport, currentPlan: currentPlan,
                     onAdjustBaseline: onAdjustBaseline, makeSession: makeSession,
                     recoveryModePicker: recoveryModePicker,
                     agentSection: agentSection,
                     cravingOptions: makeCravingOptions(),
                     savedQuestions: DefaultClinicalQuestionStore.shared,
                     makeClinicSession: makeClinicSession)
    }

    /// The one honest, goal-framed outcome metric, shown atop Learn. Reads the
    /// person's own today count + starting baseline; never a clinical claim.
    /// Learn opens with the Passport — one object that answers "where am I?" before
    /// any chart does. The goal card stays beneath it because it carries the UK
    /// cessation signpost, which the pass deliberately does not.
    @ViewBuilder
    private func learnHeader(_ progress: ProgressState) -> some View {
        VStack(spacing: Space.s5) {
            if let snapshot = makePassport?(progress.report) {
                RecoveryPassportCard(snapshot: snapshot)
            }
            // The signpost moved to the screen's footer — a route out reads better after
            // someone's own data than wedged between the pass and the chart.
            escalationSuggestion(progress.report)
        }
    }

    /// The clinician's own escalation rule, honoured — three difficult days in a row
    /// suggests booking a review. Absent unless a plan asked for it and the run is
    /// current (`EscalationWatch`), so it appears rarely and means something when it
    /// does.
    @ViewBuilder
    private func escalationSuggestion(_ report: ProgressReport) -> some View {
        let plan = DefaultContinuityPlanStore.activePlan()
        if EscalationWatch.shouldSuggestReview(days: report.days, plan: plan),
           let clinician = ContinuityAuthority.clinicianName(plan: plan) {
            EscalationSuggestionCard(clinician: clinician,
                                     condition: EscalationWatch.condition(in: plan))
        }
    }

    /// The route to free NHS stop-smoking support. Reduced from the old
    /// GoalOutcomeCard: the Passport above now states the daily number better — a
    /// weekly average against the starting number, rather than today's spot count —
    /// so only the signpost remains, which the Passport deliberately does not carry.
    private var cessationSignpost: some View {
        CessationSupportSignpost(onOpenSupport: { showingCessationSupport = true })
    }

    /// The RiskWindowCard, wired to the manual-delay entry point. `nil` when the
    /// recovery state is absent, leaving Progress exactly as it was.
    private var recoveryHeader: AnyView? {
        guard let recovery else { return nil }
        return AnyView(
            RiskWindowCard(
                state: recovery,
                onManualPrepare: {
                    if let s = makeCraving() { recoveryCraving = CravingPresentation(state: s) }
                },
                onPrepareWithClaude: {
                    if let s = makeClaudePlanner() { claudePlanner = ClaudePlannerPresentation(state: s) }
                },
                autonomyTrusted: autonomy?.stage == .trusted)
        )
    }

    /// The Factual/Encouraging/Minimal picker plus the Claude consent + saved-plan
    /// controls, refreshing the live recovery state so a mode change on Settings
    /// shows immediately on Progress.
    private var recoveryModePicker: AnyView? {
        AnyView(
            VStack(alignment: .leading, spacing: Space.s5) {
                RecoveryModePicker(preferences: recoveryPreferences,
                                   onModeChange: { _ in recovery?.refresh() })
                GoalSettingsSection(goal: goal, onOpenSupport: { showingCessationSupport = true })
                ClaudeSettingsSection(onDeleteSavedPlan: onDeleteClaudePlan)
            }
        )
    }
}

/// **Now** — the present-moment surface. Today's number, "I'm having a craving",
/// and the Settings gear. Reflection moved to Prepare (it sets tomorrow's plan),
/// keeping Now about *right now*.
struct TodayContainerView: View {
    let today: TodayState
    let makeCraving: () -> CravingState?
    /// The Settings surface, presented as a sheet from the gear. Passed in prebuilt
    /// so Now doesn't have to know Settings' dependencies.
    let settings: AnyView

    /// `CravingState` is a reference type without `Identifiable`; this wrapper gives
    /// `.fullScreenCover` the identity it needs without editing the feature type.
    private struct CravingPresentation: Identifiable { let id = UUID(); let state: CravingState }
    @State private var craving: CravingPresentation?
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            TodayView(state: today, continuityPlan: DefaultContinuityPlanStore.activePlan())
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("I'm having a craving") {
                            if let state = makeCraving() { craving = CravingPresentation(state: state) }
                        }
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.accent)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingSettings = true } label: {
                            Image(systemName: "gearshape")
                        }
                        .foregroundStyle(Palette.primary)
                        .accessibilityLabel("Settings")
                    }
                }
        }
        .fullScreenCover(item: $craving) { p in
            CravingFlowView(state: p.state)
                .onChange(of: p.state.isFinished) { _, finished in
                    if finished { craving = nil }
                }
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                settings
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showingSettings = false }
                        }
                    }
            }
        }
    }
}

/// **Prepare** — the forward-looking surface of the loop. The risk window and
/// prepared pause (RiskWindowCard, incl. Prepare-with-Claude) sit above the
/// end-of-day reflection that sets tomorrow's number. When the "what changed" card
/// says *See tomorrow's plan*, this is where it lands.
struct PrepareView: View {
    /// The RiskWindowCard (offer / pre-arm / learning states). `nil` when recovery
    /// state is unavailable — the reflection entry still stands.
    let recoveryHeader: AnyView?
    let onReflect: () -> Void
    /// The strongest context's autonomy — drives how much this screen asks vs.
    /// states as already-handled. `nil` = no learned context yet (pure learning).
    var autonomy: AutonomyAssessment? = nil

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    if let autonomy { autonomyBanner(autonomy) }
                    if let recoveryHeader { recoveryHeader }
                    reflectCard
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
            }
        }
    }

    /// The headline itself matures: a question while Puffley is still learning, a
    /// statement of what it already handles once it has earned trust.
    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(autonomy?.stage == .trusted ? "Tomorrow's already handled." : "What's the plan for next time?")
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(autonomy?.stage == .trusted
                 ? "Puffley sets your hard windows automatically now."
                 : "Get ready for the windows that tend to be hard.")
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The visible "AI is earning responsibility" indicator: fewer words + more
    /// automation as confidence rises; curiosity when a settled pattern breaks.
    private func autonomyBanner(_ a: AutonomyAssessment) -> some View {
        let (icon, title, body): (String, String, String) = {
            switch a.stage {
            case .learning:
                return ("sparkle.magnifyingglass", "Puffley is still learning your patterns",
                        "The more you log, the more it can take off your plate.")
            case .assisted:
                return ("checkmark.circle", "Puffley is getting to know your \(a.contextLabel) windows",
                        "It'll start handling more of the setup for you soon.")
            case .trusted:
                return ("checkmark.seal.fill", "Puffley handles your \(a.contextLabel) windows now",
                        "Your pause pre-arms automatically — you only step in to change it.")
            case .adaptive:
                return ("questionmark.circle", "Something's shifted in your \(a.contextLabel) routine",
                        "Puffley is paying closer attention again, and will ask before assuming.")
            }
        }()
        return HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Palette.primary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.headline).foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(body).font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(a.stage == .trusted ? Palette.primaryTint : Palette.surfaceSunken))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(body)")
    }

    /// Closing the day is a *forward* act — it sets tomorrow's number — so it lives
    /// on Prepare, not Now.
    private var reflectCard: some View {
        Button(action: onReflect) {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("Reflect on today")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                Text("Set tomorrow's number and close the day.")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.s5)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.surfaceSunken))
        }
        .buttonStyle(.plain)
    }
}

struct StoreFailureView: View {
    let message: String

    var body: some View {
        VStack(spacing: Space.s4) {
            Text(message)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .multilineTextAlignment(.center)
            Text("Restarting the app may help.")
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.canvas)
    }
}


/// A plan arriving by link is a REQUEST, not a fact: it is shown for consent and
/// nothing is written until the person accepts. A link can be sent by anyone, and
/// `onOpenURL` fires on cold launch too, so writing on open would let one tap
/// silently replace the plan the patient's real clinician issued.
private struct PendingPlanConsentSheet: View {
    let plan: ContinuityPlan
    var writeFailed = false
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s5) {
                    // The one thing the code knew and the screen did not: nothing
                    // attests to who issued this.
                    Text("Puffley can't check who sent this. Only accept it if your clinician just showed it to you.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ContinuityPlanSummaryView(plan: plan)
                }
                .padding(Space.s5)
            }
            .background(Palette.canvas)
            .navigationTitle("Plan from your clinician")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) { actions }
        }
    }

    private var actions: some View {
        VStack(spacing: Space.s3) {
            if writeFailed {
                Text("Puffley couldn't save that plan. Try again.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.outcomeOver)
            }
            PrimaryButton("Accept this plan") {
                PuffleyHaptic.commit.perform()
                onAccept()
            }
            TertiaryButton("Not now", action: onDecline)
        }
        .padding(Space.s5)
        .background(Palette.canvas)
    }
}


/// The whole plan-by-link feature as one modifier: receive, ask, then write.
///
/// Extracted because attaching it inline pushed the `WindowGroup` expression past
/// what the type-checker will do in reasonable time — and because it keeps the
/// consent flow in one readable place.
private struct ContinuityPlanImportModifier: ViewModifier {
    let root: RootRouter

    func body(content: Content) -> some View {
        content
            // The plan travels INSIDE the URL — the same payload the QR carries —
            // so this opens no network connection and works offline.
            .onOpenURL { url in root.importContinuityPlan(from: url) }
            // A plan arriving by link is a REQUEST, not a fact. Nothing is written
            // until the person accepts: a link can be sent by anyone, and
            // `onOpenURL` fires on cold launch too.
            .sheet(item: Binding(get: { root.pendingPlan },
                                 set: { if $0 == nil { root.declinePendingPlan() } })) { pending in
                PendingPlanConsentSheet(plan: pending.plan,
                                        writeFailed: root.planWriteFailed,
                                        onAccept: { root.acceptPendingPlan() },
                                        onDecline: { root.declinePendingPlan() })
            }
            // A link that fails to decode used to be completely silent.
            .alert("That plan couldn't be read",
                   isPresented: Binding(get: { root.pendingPlanError != nil },
                                        set: { if !$0 { root.dismissPlanError() } })) {
                Button("OK") { root.dismissPlanError() }
            } message: {
                Text(root.pendingPlanError?.patientMessage
                     ?? "Ask your clinician to show it again.")
            }
    }
}

private extension View {
    func continuityPlanImport(_ root: RootRouter) -> some View {
        modifier(ContinuityPlanImportModifier(root: root))
    }
}
