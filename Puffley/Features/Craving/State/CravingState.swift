import Foundation

/// Drives the reworked craving flow (craving-recommendation contract §4, §5, §7):
/// `.recommendation → .running → .outcome → (.escalation → .running → .outcome)* →
/// .finalSupport → (.talkItThrough)? → .closed`.
///
/// ## The M5 invariant (contract §4, §13)
/// Counting from the first `.running`, every journey reaches `.closed` within
/// **≤ 3 interactions** — an *interaction* is an outcome choice (It passed /
/// Still craving / I vaped) or a final-support choice (Ask / Talk / Just close).
/// `escalationStep ∈ {0,1,2}` and no path loops back into a decision. The cap is
/// enforced structurally here: `stillCraving()` promotes to `.finalSupport` once
/// `escalationStep` reaches 2, and `.finalSupport`/`.talkItThrough`/`.closed`
/// expose no branch that re-enters a decision. `interactionCount` is exposed so
/// `CravingMachineInvariantTests` can assert the cap over every reachable path.
///
/// ## One `Craving` per episode (contract §6, C3/M7)
/// A single `Craving` is created at the first `.running`, updated as the episode
/// escalates, and resolved once at the terminal transition to `.closed`. It
/// stamps the learning fields: `recommendedKind` = the step-0 recommendation's
/// kind (captured at init, regardless of what the user actually picks);
/// `usedKind` = the kind running when the episode resolves; `didEscalate` = true
/// iff the user advanced past step 0. `wasAccepted` is derived, never set.
///
/// ## Offline-safe seams (contract §8, §9; M1)
/// Tiny actions, the "Talk it through" composer, and the ❤️/planner exits are
/// injected with offline-safe defaults (`InMemoryTinyActionStore` seeded with the
/// defaults, `FixtureClaudeMomentClient`, no-op closures) so the whole flow
/// compiles, previews, and tests fully offline. The orchestrator wires the real
/// Share Sheet, `/v1/moment` HTTP client, and planner route afterwards.
///
/// The timed `.delay` round reuses the existing `DelayTimer` wall-clock math plus
/// the best-effort completion notification and `LiveActivityController` behaviour
/// (rule 2/5); untimed kinds (`.hold`, `.tinyAction`) never schedule a completion.
@MainActor
@Observable
public final class CravingState {

    /// Flow phases (contract §4). `.talkItThrough` is a presentational pass-through
    /// between a `.finalSupport` "Talk it through" choice and `.closed`; it carries
    /// only a Close (never a decision), so it adds no interaction to the M5 count.
    public enum Phase: Equatable, Sendable {
        case recommendation
        case running
        case outcome
        case escalation
        case finalSupport
        case talkItThrough
        case closed
    }

    // MARK: - Injected dependencies

    private let store: CravingStore
    private let notifications: DelayNotificationScheduling
    private let clock: () -> Date
    private let calendar: Calendar
    private let config: RecoveryConfig
    private let tinyActionStore: TinyActionStore
    private let momentClient: ClaudeMomentClient
    /// The Share-Sheet exit (contract §9) and the between-sessions planner route
    /// (§4 close). Injected so the flow stays offline/testable; the orchestrator
    /// supplies the real Share Sheet and planner navigation.
    private let onAskAFriend: () -> Void
    private let onPrepareForTomorrow: () -> Void
    /// Whether the Recovery Engine currently has something to prepare (a risk
    /// window). Drives whether "Prepare for tomorrow?" actually schedules a
    /// pre-arm or explains it's not available yet — so the button is never a
    /// silent no-op. Defaults to "nothing to prepare" for previews/tests.
    private let canPrepareForTomorrow: () -> Bool
    /// Turns the optional "what's making this harder?" words into a structured
    /// trigger + one grounding message (craving-understanding contract). Defaults to
    /// the deterministic on-device provider; the app injects the Claude-backed one
    /// (which falls back to on-device) when consent + network allow.
    private let understandingProvider: UnderstandingProvider
    /// Reconstructs a closed moment into a provenance-tagged timeline (craving-replay
    /// contract §5). Consent-gated Claude provider (falls back to deterministic) when
    /// the app injects it; deterministic on-device by default.
    private let replayProvider: ReplayProvider

    /// The person's just-typed "what's making this harder?" words, held in memory ONLY
    /// so a replay offered at close can organise them (craving-replay §2). NEVER
    /// persisted (P-R6); cleared when the flow finishes or is dismissed.
    private var lastUnderstandingText: String?

    /// True only when this flow was opened from a consented pre-arm (the user
    /// tapped the scheduled risk-window notification). Stamps the resulting
    /// craving `wasPrepared` (recovery-engine contract §6) — no other behaviour
    /// changes. Preserved from the previous flow.
    private let startedFromPreparation: Bool
    /// A pre-arm launch pre-fills the step-0 move to the tapped delay length.
    private let presetMinutes: Int?

    /// The clinician's ACTIVE Continuity Plan, or `nil` for standalone Puffley.
    ///
    /// Read once at init rather than per access, so the move Puffley leads with cannot
    /// change underneath a craving that is already in progress. Defaults to the
    /// process-wide store, matching the medication boundary — a plan has to behave
    /// identically on every path into the flow, including the ones the app wires up
    /// itself. Tests and previews inject their own.
    private let continuityPlan: ContinuityPlan?

    // MARK: - Observable flow state

    public private(set) var phase: Phase = .recommendation
    /// `0` (recommended) → `1` (one alternate) → `2` (final support). Never exceeds 2.
    public private(set) var escalationStep: Int = 0
    /// Outcome + final-support choices since the first `.running` (M5 ≤ 3).
    public private(set) var interactionCount: Int = 0
    public private(set) var isFinished: Bool = false

    /// The recommendation for the current step (§2). Worded by `RecommendationCopy`.
    public private(set) var recommendation: InterventionRecommendation
    /// The kind currently running (`nil` before the first `.running`).
    public private(set) var runningKind: InterventionKind?

    /// Timed-delay display (rule 2), recomputed each `tick()` from `DelayTimer`.
    public private(set) var remaining: TimeInterval = 0
    public private(set) var isComplete: Bool = false

    /// One AVE-interrupting reframe, set only after "I vaped" (§5).
    public private(set) var afterLapseLine: String?
    /// Whether the resolved episode passed — drives the compassionate close line.
    public private(set) var closePassed: Bool?

    /// The composed "Talk it through" line (M1/M2); `nil` while loading.
    public private(set) var talkItThroughLine: String?
    public private(set) var isTalkItThroughLoading: Bool = false

    /// Result of tapping "Prepare for tomorrow?" on the close screen. `nil` until
    /// tapped; once set, `ClosedView` shows an inline confirmation so the action
    /// always gives visible feedback instead of silently dismissing.
    public private(set) var prepareOutcome: PrepareOutcome?
    public enum PrepareOutcome: Equatable, Sendable { case scheduled, notYet }

    // MARK: - Understanding ("what's making this harder?")

    /// The one grounding message from the understanding step; `nil` until submitted.
    public private(set) var understandingMessage: String?
    public private(set) var isUnderstanding: Bool = false
    /// Set when the on-device screener OR Claude flags explicit self-harm — routes to
    /// locale-aware crisis resources and suppresses all craving coaching (U4).
    public private(set) var showCrisisResources: Bool = false
    /// Captured on the recommendation screen; stamped onto the episode `Craving` at
    /// the first `.running`. Raw words are never held here (U6).
    private var pendingTrigger: CravingTrigger?
    private var pendingTriggerSource: TriggerSource = .none

    // MARK: - Learning bookkeeping

    /// The step-0 recommendation's kind, captured once — the `recommendedKind`
    /// stamped on the episode regardless of what the user actually runs.
    private let step0RecommendedKind: InterventionKind
    /// The single `Craving` for this episode (contract §6). `nil` until first run.
    private var current: Craving?
    /// Per-round timer origin — the `Craving.startedAt` stays the *episode* start,
    /// so the moment packet's elapsed is episode-relative while the delay ring
    /// counts down the current round.
    private var runningStartedAt: Date = .distantPast
    private var runningMinutes: Int = 0

    public init(store: CravingStore,
                notifications: DelayNotificationScheduling,
                clock: @escaping () -> Date = Date.init,
                startedFromPreparation: Bool = false,
                presetDuration: DelayDuration? = nil,
                tinyActionStore: TinyActionStore = InMemoryTinyActionStore(),
                momentClient: ClaudeMomentClient = FixtureClaudeMomentClient(),
                calendar: Calendar = .current,
                config: RecoveryConfig = .default,
                onAskAFriend: @escaping () -> Void = {},
                onPrepareForTomorrow: @escaping () -> Void = {},
                canPrepareForTomorrow: @escaping () -> Bool = { false },
                understandingProvider: UnderstandingProvider = OnDeviceUnderstandingProvider(),
                replayProvider: ReplayProvider = DeterministicReplayProvider(),
                continuityPlan: ContinuityPlan? = DefaultContinuityPlanStore.activePlan()) {
        self.store = store
        self.notifications = notifications
        self.clock = clock
        self.startedFromPreparation = startedFromPreparation
        self.presetMinutes = presetDuration?.minutes
        self.tinyActionStore = tinyActionStore
        self.momentClient = momentClient
        self.calendar = calendar
        self.config = config
        self.onAskAFriend = onAskAFriend
        self.onPrepareForTomorrow = onPrepareForTomorrow
        self.canPrepareForTomorrow = canPrepareForTomorrow
        self.understandingProvider = understandingProvider
        self.replayProvider = replayProvider
        self.continuityPlan = continuityPlan

        let step0 = Self.computeRecommendation(
            step: 0, presetMinutes: presetDuration?.minutes, store: store,
            tinyActionStore: tinyActionStore, clock: clock, calendar: calendar, config: config,
            plan: continuityPlan)
        self.recommendation = step0
        self.step0RecommendedKind = step0.kind
    }

    // MARK: - Recommendation

    /// The step-`escalationStep` recommendation. Pure — reads the store's resolved
    /// history through `RecoveryEngine.recommendation` (§2). A pre-arm launch
    /// pins step 0 to the tapped delay length.
    ///
    /// When a clinician's plan is active, the engine still chooses first and the plan
    /// only ever *narrows* the result (`ContinuityInterventions`): if the engine's own
    /// pick is already something the clinician named, nothing changes at all. The
    /// engine's confidence and evidence are carried across unchanged — swapping the
    /// kind must never inflate a claim about the person's own history, so a
    /// plan-selected kind is stated with that kind's real in-context counts.
    /// - Parameter excluding: a kind the plan filter must never select — the move
    ///   that just failed. The engine already guarantees a fresh modality at
    ///   escalation; without this, narrowing to the plan could hand the just-failed
    ///   kind straight back.
    private static func computeRecommendation(
        step: Int, presetMinutes: Int?, store: CravingStore, tinyActionStore: TinyActionStore,
        clock: () -> Date, calendar: Calendar, config: RecoveryConfig,
        plan: ContinuityPlan?, excluding: InterventionKind? = nil
    ) -> InterventionRecommendation {
        if step == 0, let minutes = presetMinutes {
            return InterventionRecommendation(kind: .delay(minutes: minutes),
                                              confidence: .defaulting, evidence: .none)
        }
        let cravings = (try? store.all()) ?? []
        let enabled = tinyActionStore.enabledActions()
        let engine = RecoveryEngine.recommendation(cravings: cravings,
                                                   tinyActions: enabled,
                                                   escalationStep: step, now: clock(),
                                                   calendar: calendar, config: config)
        guard let plan else { return engine }

        // What the flow would offer anyway: the engine's own pick first, so an
        // already-endorsed engine choice wins and the plan changes nothing.
        var offered: [InterventionKind] = [engine.kind]
        offered += [.delay(minutes: 5), .hold]
        offered += enabled.map { .tinyAction(id: $0.id) }
        if let excluding { offered.removeAll { $0 == excluding } }

        guard let endorsed = ContinuityInterventions.endorsedKind(plan: plan, offered: offered),
              endorsed != engine.kind else { return engine }

        // The substituted kind gets its OWN in-context counts, never the engine
        // pick's. Confidence is then re-derived from those counts rather than
        // inherited: `.established` means "a clear per-user winner", and the endorsed
        // kind is by definition not the kind the ranking chose. Claiming otherwise
        // would put a personalised claim ("this has held for you — 0 of 0 times") on
        // a move the person may never have run.
        let evidence = RecoveryEngine.evidence(for: endorsed, cravings: cravings,
                                               now: clock(), calendar: calendar, config: config)
        return InterventionRecommendation(
            kind: endorsed,
            confidence: evidence.usedCount >= config.minRecommendationSamples ? .emerging : .defaulting,
            evidence: evidence)
    }

    /// Tiny actions available for the "Other options" affordance and the Tiny
    /// Action runner — only the ones the person kept enabled in Settings.
    public var availableTinyActions: [TinyAction] { tinyActionStore.enabledActions() }

    /// The "Other options" list: both primaries plus every Tiny Action, minus the
    /// exact kind already recommended (contract §4 — pick a *different* kind).
    public var otherOptions: [InterventionKind] {
        var options: [InterventionKind] = [.delay(minutes: 5), .hold]
        options += availableTinyActions.map { .tinyAction(id: $0.id) }
        return options.filter { $0 != recommendation.kind }
    }

    /// Human label for any kind, via the deterministic copy layer (§3).
    public func optionLabel(_ kind: InterventionKind) -> String {
        RecommendationCopy.title(
            InterventionRecommendation(kind: kind, confidence: .defaulting, evidence: .none),
            tinyActions: availableTinyActions)
    }

    public func recommendationTitle() -> String {
        RecommendationCopy.title(recommendation, tinyActions: availableTinyActions)
    }
    public func recommendationReason() -> String { RecommendationCopy.reason(recommendation) }

    /// The clinician's endorsement of the move currently being recommended, or `nil`
    /// for standalone Puffley (and whenever the plan did not name this move).
    ///
    /// Shown only at step 0. On escalation the engine deliberately picks a *different*
    /// modality from the one that just failed, and attaching a clinician's name to
    /// that fallback would credit them with a move they did not choose.
    public var continuityEndorsement: ContinuityInterventions.Attribution? {
        guard phase == .recommendation, escalationStep == 0 else { return nil }
        return ContinuityInterventions.attribution(plan: continuityPlan, kind: recommendation.kind)
    }
    public func escalationHeadline() -> String {
        RecommendationCopy.escalationTitle(recommendation, tinyActions: availableTinyActions)
    }
    public func closeText() -> String {
        RecommendationCopy.closeLine(passed: closePassed, didEscalate: escalationStep > 0)
    }
    /// A short, transparent line about on-device learning (contract §4 close),
    /// denylist-safe: no prediction, no claim, no shame.
    public func learningLine() -> String {
        "Puffley keeps track of what helps here, only on this device."
    }

    // MARK: - Understanding ("what's making this harder?")

    /// Whether the optional understanding input should be offered (contract §8):
    /// pre-intervention only, and not once a message is already shown. Does NOT add
    /// an M5 interaction — it lives on the recommendation screen.
    public var offersUnderstanding: Bool {
        (phase == .recommendation || phase == .escalation) && understandingMessage == nil && !isUnderstanding
    }

    /// Submit the optional words. Runs the on-device crisis net FIRST (U4), then the
    /// provider (Claude → on-device fallback). Only a HIGH-confidence trigger may
    /// refine the move, and the ENGINE applies it (U3) — Claude never changes the
    /// recommendation directly. The raw text is used here and dropped; only the
    /// structured trigger is captured for the episode (U6).
    public func submitUnderstanding(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard offersUnderstanding, !trimmed.isEmpty else { return }
        if CrisisScreener.isCrisis(trimmed) { showCrisisResources = true; return }
        isUnderstanding = true
        let base = recommendation
        let context = understandingContext()
        let provider = understandingProvider
        let tinyActions = tinyActionStore.enabledActions()
        Task {
            let result = await provider.understand(text: trimmed, context: context)
            if result.safetyFlag == .crisis {
                self.showCrisisResources = true
                self.isUnderstanding = false
                return
            }
            self.recommendation = RecoveryEngine.applyTriggerPolicy(
                base: base, trigger: result.trigger,
                triggerConfidence: result.confidence, tinyActions: tinyActions)
            self.pendingTrigger = result.trigger == .unknown ? nil : result.trigger
            self.pendingTriggerSource = result.source
            self.understandingMessage = result.message
            // Hold the words in memory only (never persisted) so a replay at close can
            // organise them (craving-replay §2/P-R6). Cleared on finish/dismiss.
            self.lastUnderstandingText = trimmed
            self.isUnderstanding = false
        }
    }

    /// Dismiss the crisis resources; craving coaching stays suppressed until the user
    /// chooses to continue from that screen.
    public func dismissCrisisResources() { showCrisisResources = false }

    /// The facts an understanding request may see — the current move plus the
    /// aggregate facts already computed (U7). No id, no timestamp, no raw history.
    private func understandingContext() -> UnderstandingContext {
        let history = (try? store.all()) ?? []
        return UnderstandingContext(
            recommendedMove: recommendation.kind.code,
            timeWindowLabel: recommendation.evidence.windowLabel,
            typicalCravingSeconds: MomentFacts.typicalCravingSeconds(cravings: history),
            recentPassRate: MomentFacts.recentPassRate(cravings: history),
            confidence: recommendation.confidence)
    }

    // MARK: - Running a move

    /// Start the currently recommended move.
    public func startRecommended() { start(kind: recommendation.kind) }

    /// Begin a running round for `kind`. Creates the episode `Craving` on the
    /// first run and updates it (used kind, escalation) on later rounds.
    public func start(kind: InterventionKind) {
        guard phase == .recommendation || phase == .escalation else { return }
        let now = clock()
        runningKind = kind
        if case .delay(let m) = kind { runningMinutes = m } else { runningMinutes = 0 }
        runningStartedAt = now

        if current == nil {
            // First run — open the episode. `startedAt` is the episode origin.
            let craving = Craving(timestamp: now, delayMinutes: runningMinutes, startedAt: now,
                                  wasPrepared: startedFromPreparation,
                                  recommendedKind: step0RecommendedKind, usedKind: kind,
                                  didEscalate: escalationStep > 0,
                                  triggerCategory: pendingTrigger, triggerSource: pendingTriggerSource)
            current = craving
            try? store.append(craving)
        } else if var craving = current {
            // `delayMinutes` is the episode's first-round length (immutable on
            // `Craving`); later rounds' timing lives in the state's `runningMinutes`.
            craving.usedKind = kind
            if escalationStep > 0 { craving.didEscalate = true }
            // A trigger given later (e.g. at escalation) updates the episode; never clobber
            // an existing one with nil.
            if pendingTriggerSource != .none {
                craving.triggerCategory = pendingTrigger
                craving.triggerSource = pendingTriggerSource
            }
            current = craving
            try? store.update(craving)
        }

        // Timed delay: reuse the wall-clock ring, schedule the best-effort
        // completion notification + Live Activity. Untimed kinds never schedule.
        if case .delay(let minutes) = kind {
            remaining = DelayTimer.remaining(startedAt: now, minutes: minutes, now: now)
            isComplete = false
            if let id = current?.id {
                LiveActivityController.startCravingDelay(cravingID: id, startedAt: now, minutes: minutes)
                let fire = now.addingTimeInterval(TimeInterval(minutes * 60))
                Task {
                    await notifications.requestAuthorizationIfNeeded()
                    await notifications.scheduleCompletion(cravingID: id, at: fire)
                }
            }
            if let duration = DelayDuration(rawValue: minutes) { try? store.setLastUsedDuration(duration) }
        } else {
            remaining = 0
            isComplete = false
        }
        phase = .running
    }

    /// Whether the current running round is a timed delay (drives the ticking ring).
    public var isTimedRunning: Bool {
        if case .delay = runningKind { return true }
        return false
    }

    /// Fraction of the timed delay already elapsed (0…1) — read-only, derived from
    /// `runningKind`'s minutes and `remaining`. Drives the "clearing sky" backdrop
    /// of the pause (`ClearingSky`): the weather lifts as the pause is waited out.
    /// Returns 0 outside a `.delay` round, so non-timed rounds keep a calm sky.
    public var delayProgress: Double {
        guard case .delay(let minutes) = runningKind, minutes > 0 else { return 0 }
        let total = Double(minutes) * 60
        return min(1, max(0, (total - remaining) / total))
    }

    /// Recompute the delay ring; flip to `.outcome` exactly when it hits zero
    /// (rule 2). No-op for untimed rounds.
    public func tick() {
        guard phase == .running, isTimedRunning else { return }
        remaining = DelayTimer.remaining(startedAt: runningStartedAt, minutes: runningMinutes, now: clock())
        if remaining <= 0 {
            isComplete = true
            finishRunningRound()
        }
    }

    /// Leave the running round for the outcome prompt — the delay's "I'm done
    /// waiting" and the hold/tiny "Done". Cancels the round's side effects; never
    /// records an outcome (that happens only at the outcome prompt).
    public func finishRunningRound() {
        guard phase == .running else { return }
        cancelRunningSideEffects()
        phase = .outcome
    }

    // MARK: - Outcome (contract §5, C4)

    /// "It passed" — the only resisted outcome. Resolves the episode.
    public func recordPassed() {
        guard phase == .outcome else { return }
        interactionCount += 1
        resolve(outcome: .resisted, passed: true)
    }

    /// "I vaped" — non-punitive; resolves with one AVE-interrupting reframe (§5).
    public func recordVaped() {
        guard phase == .outcome else { return }
        interactionCount += 1
        afterLapseLine = RecommendationCopy.afterLapseReframe()
        resolve(outcome: .gaveIn, passed: false)
    }

    /// "Still craving" — NOT an outcome (C4). Advances one escalation step, or, at
    /// the cap (`escalationStep` reaching 2), to final support. Structurally
    /// enforces the M5 ceiling: no third running round is ever offered.
    public func stillCraving() {
        guard phase == .outcome, escalationStep < 2 else { return }
        interactionCount += 1
        escalationStep += 1
        if var craving = current { craving.didEscalate = true; current = craving; try? store.update(craving) }
        if escalationStep >= 2 {
            phase = .finalSupport
        } else {
            recommendation = Self.computeRecommendation(
                step: escalationStep, presetMinutes: nil, store: store,
                tinyActionStore: tinyActionStore, clock: clock, calendar: calendar, config: config,
                plan: continuityPlan, excluding: runningKind ?? recommendation.kind)
            understandingMessage = nil   // offer the optional input again at escalation
            phase = .escalation
        }
    }

    // MARK: - Final support (contract §7) — always the user's choice

    /// ❤️ Ask a friend — presents the injected Share Sheet, then closes (§9).
    public func chooseAskAFriend() {
        guard phase == .finalSupport else { return }
        interactionCount += 1
        onAskAFriend()
        resolve(outcome: nil, passed: nil)
    }

    /// 🤖 Talk it through — shows exactly one composed line (M2), then a Close.
    /// Choosing it is the final-support interaction; the Close that follows is not.
    public func chooseTalkItThrough() {
        guard phase == .finalSupport else { return }
        interactionCount += 1
        phase = .talkItThrough
        isTalkItThroughLoading = true
        talkItThroughLine = nil
        let packet = momentPacket()
        let client = momentClient
        Task {
            let composed: ClaudeMomentResponse
            if let response = try? await client.line(for: packet),
               case .success(let valid) = ClaudeMomentValidator.validate(response, against: packet) {
                composed = valid
            } else {
                // Offline / any failure → the deterministic composed line (M1).
                composed = ClaudeMomentFixture.response(for: packet)
            }
            self.talkItThroughLine = composed.line
            self.isTalkItThroughLoading = false
        }
    }

    /// Just close — no human, no model; straight to the compassionate close (§7).
    public func chooseJustClose() {
        guard phase == .finalSupport else { return }
        interactionCount += 1
        resolve(outcome: nil, passed: nil)
    }

    /// Close from the "Talk it through" line — a pass-through, never an interaction.
    public func closeTalkItThrough() {
        guard phase == .talkItThrough else { return }
        resolve(outcome: nil, passed: nil)
    }

    /// Build the moment packet from facts the episode holds plus the user's own
    /// resolved history (contract §8). The optional `typicalCravingSeconds` /
    /// `recentPassRate` facts come from `MomentFacts` and are `nil` on thin data
    /// (M4) — the in-progress episode is unresolved, so it never self-counts.
    private func momentPacket() -> ClaudeMomentPacket {
        let origin = current?.startedAt ?? runningStartedAt
        let elapsed = max(0, Int(clock().timeIntervalSince(origin)))
        let history = (try? store.all()) ?? []
        return ClaudeMomentPacket(
            timeWindowLabel: recommendation.evidence.windowLabel,
            cravingElapsedSeconds: elapsed,
            typicalCravingSeconds: MomentFacts.typicalCravingSeconds(cravings: history),
            recentPassRate: MomentFacts.recentPassRate(cravings: history),
            confidence: recommendation.confidence)
    }

    // MARK: - Close / dismissal

    /// Resolve the single episode `Craving` once and move to `.closed`. Stamps
    /// `endedAt` (idempotently) and, when the user chose an outcome, `outcome`;
    /// a final-support close leaves `outcome` nil (they never said passed/vaped).
    private func resolve(outcome: CravingOutcome?, passed: Bool?) {
        closePassed = passed
        if var craving = current {
            if craving.endedAt == nil { craving.endedAt = clock() }
            if let outcome { craving.outcome = outcome }
            current = craving
            try? store.update(craving)
        }
        cancelRunningSideEffects()
        phase = .closed
    }

    /// The compassionate close's "Done" — dismisses the flow. Drops the ephemeral
    /// words (P-R6): once the flow is done, nothing retains them.
    public func finish() { lastUnderstandingText = nil; isFinished = true }

    // MARK: - Replay (craving-replay contract §5/§8)

    /// Whether a replay can be offered at close — an episode exists and it has been
    /// resolved (we are on the close screen). Structured-only if no words were given.
    public var canReplay: Bool { current != nil && phase == .closed }

    /// The ephemeral input for reconstructing THIS episode: the resolved `Craving`
    /// plus the in-memory words (nil if none) and the available Tiny Actions. The
    /// words are passed by value and never persisted (P-R6).
    public var replayInput: ReplayInput? {
        guard let craving = current else { return nil }
        return ReplayInput(craving: craving, rawText: lastUnderstandingText,
                           tinyActions: tinyActionStore.all())
    }

    /// Build the replay read-model for this episode. Reuses the SAME Engine-owned
    /// prepare closures the close screen uses (craving-replay §7), so "Prepare earlier
    /// next time" schedules a real pre-arm only when the Engine has a window.
    public func makeReplayState() -> ReplayState? {
        guard let input = replayInput else { return nil }
        return ReplayState(input: input, provider: replayProvider, clock: clock, calendar: calendar,
                           onPrepareEarlier: onPrepareForTomorrow, canPrepareEarlier: canPrepareForTomorrow)
    }

    // MARK: - Prepared-action follow-through (personal-patterns §2, P5)

    /// Whether to ask "did you do your prepared action?" — only when this episode was
    /// opened from a consented pre-arm. Independent of, and never a substitute for,
    /// the terminal outcome.
    public var shouldAskPlanFollowThrough: Bool { startedFromPreparation }

    /// Record whether the user followed their prepared support action. Stamps the
    /// episode `Craving` (additive field); never touches `outcome`.
    public func recordPlanFollowThrough(_ value: PlanFollowThrough) {
        guard var craving = current else { return }
        craving.planFollowThrough = value
        current = craving
        try? store.update(craving)
    }

    /// "Prepare for tomorrow?" — arranges the consented pre-arm when the Recovery
    /// Engine has a risk window, and ALWAYS sets an inline confirmation (never a
    /// silent dismiss). "Done" then dismisses. Idempotent.
    public func prepareForTomorrow() {
        guard prepareOutcome == nil else { return }
        if canPrepareForTomorrow() {
            onPrepareForTomorrow()
            prepareOutcome = .scheduled
        } else {
            prepareOutcome = .notYet
        }
    }

    /// The inline confirmation shown after "Prepare for tomorrow?" — denylist-safe,
    /// no prediction/claim/shame.
    public func prepareConfirmationText() -> String {
        switch prepareOutcome {
        case .scheduled: return "You're set — Puffley will check in before your window tomorrow."
        case .notYet, .none: return "Once Puffley learns your pattern, it'll suggest a good time to prepare."
        }
    }

    /// Safety net: the flow was dismissed without reaching an outcome. Persists
    /// `endedAt` once (outcome stays nil) and finishes, so a dismissed episode is
    /// never left looking like it is still running.
    public func dismissWithoutOutcome() {
        if var craving = current, craving.endedAt == nil {
            craving.endedAt = clock()
            current = craving
            try? store.update(craving)
        }
        cancelRunningSideEffects()
        lastUnderstandingText = nil
        isFinished = true
    }

    /// Cancel the current episode's best-effort notification + Live Activity.
    /// Idempotent and safe to call when nothing is scheduled.
    private func cancelRunningSideEffects() {
        guard let id = current?.id else { return }
        Task {
            await notifications.cancel(cravingID: id)
            await LiveActivityController.endCravingDelay(cravingID: id)
        }
    }

    // MARK: - Previews

    /// A state parked in `phase`, wired to in-memory/offline defaults so previews,
    /// the DEBUG `-cravingPhase` route, and the overflow regression tests need no
    /// persistence. `remaining` seeds the running ring.
    ///
    /// - Parameter continuityPlan: an active clinician plan, for the endorsed
    ///   variant. Defaults to `nil` — standalone Puffley — so every existing preview
    ///   and regression measurement is unchanged.
    public static func preview(_ phase: Phase, remaining: TimeInterval = 240,
                               continuityPlan: ContinuityPlan? = nil) -> CravingState {
        let state = CravingState(store: InMemoryCravingStore(), notifications: NoopNotificationScheduler(),
                                 continuityPlan: continuityPlan)
        let now = Date()
        switch phase {
        case .recommendation:
            break
        case .running:
            state.runningKind = .delay(minutes: 5)
            state.runningStartedAt = now
            state.runningMinutes = 5
            state.remaining = remaining
            state.current = Craving(timestamp: now, delayMinutes: 5, startedAt: now,
                                    recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5))
        case .outcome:
            state.runningKind = .delay(minutes: 5)
        case .escalation:
            state.escalationStep = 1
            state.recommendation = InterventionRecommendation(
                kind: .tinyAction(id: "walk"), confidence: .defaulting, evidence: .none)
        case .finalSupport:
            state.escalationStep = 2
        case .talkItThrough:
            state.escalationStep = 2
            state.talkItThroughLine = ClaudeMomentFixture.response(for: state.momentPacket()).line
        case .closed:
            state.closePassed = true
        }
        state.phase = phase
        return state
    }
}
