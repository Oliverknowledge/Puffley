import Foundation

/// Drives the Craving Replay screen (craving-replay contract §8). Screens the raw
/// words for crisis FIRST (P-R8), asks the provider (Claude when consented, else
/// deterministic) for a reconstruction, and lets the user edit/remove their own
/// events or dismiss an interpretation. On-demand only — nothing here is persisted
/// (P-R6/§1); edits mutate the in-memory reconstruction the user is looking at.
@MainActor
@Observable
public final class ReplayState: Identifiable {

    public nonisolated let id = UUID()
    public enum PrepareOutcome: Equatable, Sendable { case scheduled, notYet }

    private let input: ReplayInput
    private let provider: ReplayProvider
    private let clock: () -> Date
    private let calendar: Calendar
    /// The EXISTING Engine-owned prepare path (contract §7). Replay only suggests +
    /// hands off; it never invents a schedule.
    private let onPrepareEarlier: () -> Void
    private let canPrepareEarlier: () -> Bool

    public private(set) var events: [CravingReplayEvent] = []
    public private(set) var observation: String?
    public private(set) var earlierPoint: ReplayEarlierPoint?
    public private(set) var isSufficient: Bool = true
    public private(set) var source: TriggerSource = .onDevice
    public private(set) var isLoading: Bool = false
    /// Set when the raw words trip the on-device crisis net — suppresses the whole
    /// replay and routes to locale-aware resources (P-R8/§9).
    public private(set) var showCrisisResources = false
    public private(set) var prepareOutcome: PrepareOutcome?

    public init(input: ReplayInput,
                provider: ReplayProvider = DeterministicReplayProvider(),
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current,
                onPrepareEarlier: @escaping () -> Void = {},
                canPrepareEarlier: @escaping () -> Bool = { false }) {
        self.input = input
        self.provider = provider
        self.clock = clock
        self.calendar = calendar
        self.onPrepareEarlier = onPrepareEarlier
        self.canPrepareEarlier = canPrepareEarlier
    }

    /// Reconstruct the moment. Crisis screen the words BEFORE anything else (§9); on a
    /// hit, suppress replay and show resources. Otherwise ask the provider and publish
    /// the reconstruction. Idempotent enough for a single screen appearance.
    public func load() {
        if let words = input.rawText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !words.isEmpty, CrisisScreener.isCrisis(words) {
            showCrisisResources = true
            isSufficient = false
            return
        }
        isLoading = true
        let input = self.input
        let provider = self.provider
        let now = clock()
        let calendar = self.calendar
        Task {
            let replay = await provider.replay(for: input, now: now, calendar: calendar)
            self.events = replay.events
            self.observation = replay.observation
            self.earlierPoint = replay.earlierPoint
            self.isSufficient = replay.isSufficient
            self.source = replay.source
            self.isLoading = false
        }
    }

    /// Dismiss the crisis resources (craving coaching stays suppressed).
    public func dismissCrisisResources() { showCrisisResources = false }

    // MARK: - Edit / remove (in-memory only; contract §8)

    /// Whether an event may be edited — only the person's own reported events. App-
    /// recorded facts and Claude interpretations are not free-text editable.
    public func canEdit(_ event: CravingReplayEvent) -> Bool { event.source == .userReported }
    /// Whether an event may be removed — the person's own events and Claude's
    /// interpretations (marking one inaccurate). App-recorded truth cannot be removed.
    public func canRemove(_ event: CravingReplayEvent) -> Bool { event.source != .appRecorded }

    /// Edit the text of a user-reported event; no-op otherwise. Keeps provenance.
    public func editText(_ id: UUID, to newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let idx = events.firstIndex(where: { $0.id == id }), events[idx].source == .userReported else { return }
        let e = events[idx]
        events[idx] = CravingReplayEvent(id: e.id, order: e.order, source: e.source, kind: e.kind,
                                         text: trimmed, timestamp: e.timestamp, confidence: e.confidence,
                                         supportingInputIDs: e.supportingInputIDs)
    }

    /// Remove a user-reported event or a Claude interpretation; app-recorded truth is
    /// protected. Renumbers `order` so the sequence stays contiguous.
    public func remove(_ id: UUID) {
        guard let idx = events.firstIndex(where: { $0.id == id }), events[idx].source != .appRecorded else { return }
        events.remove(at: idx)
        events = events.enumerated().map { $0.element.reordered($0.offset) }
    }

    /// Mark a Claude interpretation as inaccurate (removes it). Alias for `remove`
    /// scoped to interpretations, for the UI's "this isn't right" affordance.
    public func markInaccurate(_ id: UUID) {
        guard let e = events.first(where: { $0.id == id }), e.source == .claudeInterpretation else { return }
        remove(id)
    }

    // MARK: - Prepared-action handoff (contract §7)

    /// "Prepare earlier next time" — routes to the EXISTING Engine prepare path when a
    /// risk window exists; always sets an inline confirmation (never a silent no-op).
    public func prepareEarlier() {
        guard prepareOutcome == nil else { return }
        if canPrepareEarlier() {
            onPrepareEarlier()
            prepareOutcome = .scheduled
        } else {
            prepareOutcome = .notYet
        }
    }

    public func prepareConfirmationText() -> String {
        switch prepareOutcome {
        case .scheduled: return "You're set — Puffley will check in earlier next time."
        case .notYet, .none: return "Once Puffley learns your pattern, it'll suggest a good time to prepare earlier."
        }
    }

    // MARK: - Previews

    /// A state parked with a fixed reconstruction — no provider, no async, no network.
    public static func preview(_ replay: CravingReplay) -> ReplayState {
        let craving = Craving(timestamp: Date(), delayMinutes: 5, startedAt: Date())
        let state = ReplayState(input: ReplayInput(craving: craving, rawText: nil))
        state.events = replay.events
        state.observation = replay.observation
        state.earlierPoint = replay.earlierPoint
        state.isSufficient = replay.isSufficient
        state.source = replay.source
        return state
    }
}
