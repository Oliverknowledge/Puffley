import Foundation

/// Closes the loop for one episode: load the shared state → learn from the
/// outcome → apply the validated transitions → persist → expose the three
/// user-facing lines. This is the seam the craving flow / agent calls when an
/// episode finishes, and the seam the "what changed" card reads.
@MainActor
@Observable
public final class RecoveryLoopState {

    public struct Outcome: Equatable {
        public let whatHappened: String
        public let whatLearned: String
        public let whatChangesNext: String
        public let changed: Bool
        public var planUpdated: Bool = false
    }

    public private(set) var lastOutcome: Outcome?

    private let store: RecoveryStateStore
    public init(store: RecoveryStateStore) { self.store = store }

    /// The current shared model (for features that read it — Preparation, Learn view).
    public var currentState: PersonalRecoveryState { store.load() }

    /// Run Observe → Learn → Update-plan for a completed episode and persist it.
    @discardableResult
    public func recordEpisode(_ episode: EpisodeSummary, now: Date = Date()) -> Outcome {
        var state = store.load()
        let result = RecoveryLearning.learn(from: episode, state: state, now: now)
        for transition in result.transitions {
            state = RecoveryStateReducer.apply(transition, to: state)
        }
        store.save(state)
        let planMoved = result.transitions.contains { if case .planUpdated = $0 { true } else { false } }
        let outcome = Outcome(whatHappened: result.whatHappened, whatLearned: result.whatLearned,
                              whatChangesNext: result.whatChangesNext, changed: result.changed,
                              planUpdated: planMoved)
        lastOutcome = outcome
        return outcome
    }

    /// Replay → Learning: a completed episode's reconstruction contributes
    /// validated evidence (or a bounded candidate / question / explicit no-change)
    /// to the shared model, and may reconsider preparation. `candidate` is Claude's
    /// proposal; nil uses the deterministic fallback. Stamps the plan-change time
    /// for hysteresis when the plan actually moves.
    @discardableResult
    public func recordReplay(episode: EpisodeSummary, replayEventIDs: Set<String>,
                             candidate: ReplayLearningCandidate? = nil, now: Date = Date()) -> Outcome {
        var state = store.load()
        state = RecoveryStateReducer.apply(.episodeRecorded(episode), to: state)   // counts include it
        let effective = candidate ?? ReplayLearning.deterministicCandidate(
            episode: episode, replayEventIDs: replayEventIDs, state: state)
        let result = ReplayLearning.apply(candidate: effective, replayEventIDs: replayEventIDs, state: state, now: now)
        for transition in result.transitions { state = RecoveryStateReducer.apply(transition, to: state) }
        if result.planUpdated { state.planChangedAt = now }
        store.save(state)
        let outcome = Outcome(whatHappened: result.whatHappened, whatLearned: result.whatLearned,
                              whatChangesNext: result.whatChangesNext, changed: result.changed,
                              planUpdated: result.planUpdated)
        lastOutcome = outcome
        return outcome
    }
    /// Persist a state that an authorised path has already produced and validated.
    ///
    /// Used by the post-lapse strategy revision (`presentSlipRecovery`), where the new
    /// state is the output of `StrategyReview.apply` — Claude proposes, the existing
    /// validator and reducer dispose, and only the state they *returned* is written.
    /// Nothing here re-decides anything; it is the commit step of a decision made under
    /// the usual rules.
    ///
    /// Deliberately distinct from the DEBUG-only `seedState`, which writes arbitrary
    /// demo history. Sharing one method for both would mean a shipped code path calling
    /// something documented as demo scaffolding — which is exactly the confusion that
    /// kept Release from compiling.
    public func commitRevisedState(_ state: PersonalRecoveryState) {
        store.save(state)
        lastOutcome = nil
    }
}

#if DEBUG
public extension RecoveryLoopState {
    /// Reset the persisted shared model so a demo route starts clean.
    func resetForDemo() { store.clear(); lastOutcome = nil }

    /// Seed the persisted shared model directly (demo scaffolding). Writes raw
    /// history so the REAL agent path can read it — it never bypasses the handler,
    /// client, or policy; it only puts believable data in front of them.
    func seedState(_ state: PersonalRecoveryState) { store.save(state); lastOutcome = nil }

    /// The Replay→Learning demo: three work replays across two days. The first
    /// adds evidence (no change), then a low-confidence candidate forms, and the
    /// third crosses the eligibility threshold — so `lastOutcome` is the
    /// plan-updated "what changed next".
    static func replayLearnDemo(now: Date = Date()) -> RecoveryLoopState {
        let loop = RecoveryLoopState(store: InMemoryRecoveryStateStore())
        let base = now.addingTimeInterval(-2 * 86_400)
        let rids: Set<String> = ["r1", "r2", "r3"]
        func ep(day: Int, outcome: String = "passed") -> EpisodeSummary {
            EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17,
                           source: "claude", interpretation: "Leaving work preceded a craving.",
                           proposedActionID: "startPreparedPause", accepted: true, outcome: outcome,
                           learningApplied: "", occurredAt: base.addingTimeInterval(Double(day) * 86_400))
        }
        _ = loop.recordReplay(episode: ep(day: 0), replayEventIDs: rids, now: base)
        _ = loop.recordReplay(episode: ep(day: 0), replayEventIDs: rids, now: base)
        loop.recordReplay(episode: ep(day: 1), replayEventIDs: rids, now: base.addingTimeInterval(86_400))
        return loop
    }
}

public extension RecoveryLoopState {
    /// A demo that closes the loop end-to-end: seeds enough prior history that a
    /// passed episode crosses the evidence threshold, so the card shows a real
    /// plan change. `changed: false` seeds nothing → the honest no-change path.
    static func demo(changed: Bool, now: Date = Date()) -> RecoveryLoopState {
        var seed = PersonalRecoveryState.empty
        if changed {
            // One prior "work" episode already on file, so this one is the 2nd → asserts.
            seed.recentEpisodes.append(EpisodeSummary(
                sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17, source: "claude",
                interpretation: "Leaving work preceded a craving.", proposedActionID: "startPreparedPause",
                accepted: true, outcome: "passed", learningApplied: "recorded",
                occurredAt: now.addingTimeInterval(-86_400)))
        }
        let state = RecoveryLoopState(store: InMemoryRecoveryStateStore(seed: seed))
        let episode = EpisodeSummary(
            sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17, source: "claude",
            interpretation: "Leaving work preceded a craving.", proposedActionID: "startPreparedPause",
            accepted: true, outcome: "passed", learningApplied: "", occurredAt: now)
        state.recordEpisode(episode, now: now)
        return state
    }
}
#endif
