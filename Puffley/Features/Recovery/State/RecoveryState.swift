import Foundation

/// Drives the Recovery surface: derives the current `RecoveryInsight` from the
/// read-only puff/craving stores and runs the consented Offer → Act state
/// machine (recovery-engine contract §5, §8). It owns **no** engine formula and
/// **no** persistence logic — it reads the frozen `RecoveryEngine` API and the
/// injected stores/scheduler behind their protocols.
///
/// Honesty & consent invariants (contract §0, §5):
/// - Nothing here starts a delay or a Live Activity, now or in the future. The
///   only side effect of accepting an offer is scheduling a *reminder* through
///   `PreparationScheduling` and recording a `Preparation`; the delay itself is
///   always a later, deliberate, foreground tap the orchestrator wires up.
/// - Every scheduler call is best-effort and non-blocking: a denied permission
///   never blocks the UI — the preparation is simply recorded as
///   `.notificationUnavailable` and the manual delay stays available.
/// - `decline()` changes **no** behavioural, taper, or preference state — it only
///   hides the offer for this session.
///
/// `preview(_:)` builds in-memory-backed states with hand-set insights so every
/// visual scenario renders deterministically even while `RecoveryEngine` still
/// returns `.empty` (Agent A fills the real bodies in parallel).
@MainActor
@Observable
public final class RecoveryState {

    // MARK: Injected dependencies

    private let puffStore: PuffStore
    private let cravingStore: CravingStore
    private var preferences: RecoveryPreferences
    private let preparationStore: PreparationStore
    private let scheduler: PreparationScheduling
    private let config: RecoveryConfig
    private let clock: () -> Date
    private let calendar: Calendar

    // MARK: Observed state

    /// The engine's current read of the data. Recomputed on `refresh()`.
    public private(set) var insight: RecoveryInsight

    /// Supplies the closed loop's learned high-risk context, if any. Injected by
    /// the app (nil in isolation, so existing behaviour/tests are unchanged). When
    /// it returns a strong context, Preparation pre-arms against THAT window.
    public var sharedContextProvider: (() -> HighRiskContext?)?

    /// Preparation's effective plan: the engine's window, or the shared learned
    /// window when one is strong enough (with a "This plan changed because…" reason).
    public var preparationPlan: PreparationPlan {
        PreparationPlanner.plan(insight: insight, sharedContext: sharedContextProvider?())
    }

    /// "This plan changed because…" — non-nil when the shared model moved the window.
    public var planChangeReason: String? { preparationPlan.changeReason }

    /// How much interpretation to show (contract §4). Mirror of the persisted
    /// preference; the `didSet` writes back so Settings and this surface agree.
    public var mode: PresentationMode {
        didSet { preferences.mode = mode }
    }

    /// Whether preparation offers may appear at all (contract §4, §9).
    public private(set) var offersEnabled: Bool

    /// The duration the offer will prepare, seeded from the last delay the user
    /// chose (reuses the craving flow's `DelayDuration` presets, contract §5).
    public var selectedDuration: DelayDuration

    /// The active pre-arm, if one is pending — `.scheduled` (a reminder was
    /// placed) or `.notificationUnavailable` (consented, but no reminder could
    /// be shown; the manual delay still works).
    public private(set) var activePreparation: Preparation?

    /// Session-only: set when the user declines or accepts, so the offer doesn't
    /// re-appear until the next `refresh()` produces a new situation. Never
    /// persisted — declining changes nothing durable (contract §5).
    private var offerDismissed = false

    // MARK: Init

    public init(puffStore: PuffStore,
                cravingStore: CravingStore,
                preferences: RecoveryPreferences,
                preparationStore: PreparationStore,
                scheduler: PreparationScheduling,
                config: RecoveryConfig = .default,
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current) {
        self.puffStore = puffStore
        self.cravingStore = cravingStore
        self.preferences = preferences
        self.preparationStore = preparationStore
        self.scheduler = scheduler
        self.config = config
        self.clock = clock
        self.calendar = calendar
        self.mode = preferences.mode
        self.offersEnabled = preferences.offersEnabled
        self.selectedDuration = (try? cravingStore.lastUsedDuration()) ?? .standard
        self.insight = Self.compute(puffStore: puffStore, cravingStore: cravingStore,
                                    now: clock(), calendar: calendar, config: config)
        loadActivePreparation()
    }

    // MARK: Derived UI state

    /// Whether the explicit preparation offer should be shown: a window exists,
    /// offers are on, we aren't in minimal mode, nothing is already prepared, and
    /// the user hasn't dismissed it this session.
    public var showsOffer: Bool {
        mode != .minimal
            && offersEnabled
            && preparationPlan.effectiveWindow != nil
            && activePreparation == nil
            && !offerDismissed
    }

    /// Whether a prepared window is currently active.
    public var showsPrepared: Bool { activePreparation != nil }

    // MARK: Observe

    /// Recompute the insight and reload preferences/active preparation from their
    /// stores. Cheap; safe to call on appear.
    public func refresh() {
        insight = Self.compute(puffStore: puffStore, cravingStore: cravingStore,
                               now: clock(), calendar: calendar, config: config)
        mode = preferences.mode
        offersEnabled = preferences.offersEnabled
        loadActivePreparation()
    }

    private static func compute(puffStore: PuffStore, cravingStore: CravingStore,
                                now: Date, calendar: Calendar, config: RecoveryConfig) -> RecoveryInsight {
        let puffs = (try? puffStore.allEntries()) ?? []
        let cravings = (try? cravingStore.all()) ?? []
        return RecoveryEngine.insight(puffs: puffs, cravings: cravings,
                                      now: now, calendar: calendar, config: config)
    }

    private func loadActivePreparation() {
        let all = (try? preparationStore.all()) ?? []
        activePreparation = all
            .filter { $0.state == .scheduled || $0.state == .notificationUnavailable }
            .max(by: { $0.createdAt < $1.createdAt })
    }

    // MARK: Act — Offer state machine

    /// Accept the offer for the currently selected duration.
    public func accept() { accept(duration: selectedDuration) }

    /// Consent to preparing a delay for the next occurrence of the risk window.
    /// Records the `Preparation` immediately (so the UI updates at once) and then
    /// asks the scheduler to place a reminder, resolving the state to `.scheduled`
    /// or `.notificationUnavailable`. Never blocks; never starts a delay.
    public func accept(duration: DelayDuration) {
        guard let window = preparationPlan.effectiveWindow else { return }
        // Idempotent: at most one active pre-arm at a time (contract §12). A
        // second accept — a rapid double-tap, or a caller that bypasses the
        // `showsOffer` gate — must not append a second Preparation or schedule a
        // duplicate notification, orphaning the first. To change a pending
        // pre-arm the user cancels it first (the prepared state offers that).
        guard activePreparation == nil else { return }
        selectedDuration = duration
        let now = clock()
        let fireDate = nextOccurrence(startHour: window.startHour, after: now)
        let prep = Preparation(createdAt: now,
                               windowStartHour: window.startHour,
                               windowEndHour: window.endHour,
                               targetFireDate: fireDate,
                               durationMinutes: duration.minutes,
                               state: .scheduled)
        try? preparationStore.append(prep)
        activePreparation = prep
        offerDismissed = true

        let scheduler = self.scheduler
        let store = self.preparationStore
        let id = prep.id
        let minutes = duration.minutes
        Task { @MainActor [weak self] in
            await scheduler.requestAuthorizationIfNeeded()
            let placed = await scheduler.schedule(preparationID: id, fireDate: fireDate, durationMinutes: minutes)
            guard let self, self.activePreparation?.id == id else { return }  // cancelled/replaced meanwhile — don't resurrect
            var updated = prep
            updated.state = placed ? .scheduled : .notificationUnavailable
            try? store.update(updated)
            self.activePreparation = updated
        }
    }

    /// Decline the offer. Non-punitive and inert: hides the offer for this
    /// session and changes nothing durable (contract §5).
    public func decline() {
        offerDismissed = true
    }

    /// Turn off all future preparation offers (contract §4).
    public func disableOffers() {
        offersEnabled = false
        preferences.offersEnabled = false
        offerDismissed = true
    }

    /// Switch presentation mode (e.g. to `.minimal` from the offer).
    public func setMode(_ newMode: PresentationMode) {
        mode = newMode
    }

    /// Cancel the pending pre-arm: mark it cancelled, drop it from the surface,
    /// and best-effort cancel the reminder.
    public func cancelPreparation() {
        guard var prep = activePreparation else { return }
        prep.state = .cancelled
        try? preparationStore.update(prep)
        activePreparation = nil
        let scheduler = self.scheduler
        let id = prep.id
        Task { await scheduler.cancel(preparationID: id) }
    }

    // MARK: Helpers

    /// The next clock time whose hour equals the window's start hour, after
    /// `date`. Uses the injected calendar's timezone so it matches the buckets.
    private func nextOccurrence(startHour: Int, after date: Date) -> Date {
        var components = DateComponents()
        components.hour = startHour
        components.minute = 0
        components.second = 0
        return calendar.nextDate(after: date, matching: components,
                                 matchingPolicy: .nextTime, direction: .forward)
            ?? date.addingTimeInterval(3600)
    }
}

#if DEBUG
public extension RecoveryState {

    /// The visual scenarios exercised by `#Preview`s and `-DEBUG` validation.
    enum Scenario {
        case empty
        case sparse
        case tentativeWindow
        case establishedWindow
        case unstableLogging
        case offerVisible
        case prepared
        case notificationUnavailable
        case comparisonVisible
        case minimal
    }

    /// No-persistence factory. Builds in-memory stores and sets the insight/mode/
    /// preparation directly so each scenario renders deterministically regardless
    /// of the (still-stubbed) engine.
    static func preview(_ scenario: Scenario) -> RecoveryState {
        let prefs = InMemoryRecoveryPreferences(mode: scenario == .minimal ? .minimal : .factual,
                                                offersEnabled: true)
        let prepStore = InMemoryPreparationStore()
        let state = RecoveryState(puffStore: InMemoryPuffStore(),
                                  cravingStore: InMemoryCravingStore(),
                                  preferences: prefs,
                                  preparationStore: prepStore,
                                  scheduler: NoopPreparationScheduler())
        state.insight = Self.previewInsight(scenario)

        switch scenario {
        case .prepared:
            state.activePreparation = Self.previewPreparation(state: .scheduled)
        case .notificationUnavailable:
            state.activePreparation = Self.previewPreparation(state: .notificationUnavailable)
        default:
            break
        }
        return state
    }

    private static func previewInsight(_ scenario: Scenario) -> RecoveryInsight {
        switch scenario {
        case .empty:
            return .empty

        case .sparse:
            return RecoveryInsight(
                riskWindow: nil, confidence: .insufficient, loggingConsistency: .unknown,
                dataState: .sparse,
                comparison: nil,
                evidence: InsightEvidence(totalEvents: 6, observationSpanDays: 5, loggedDays: 3,
                                          bucketCounts: [0, 0, 0, 1, 0, 1, 0, 2, 1, 1, 0, 0], bucketHours: 2))

        case .tentativeWindow:
            return RecoveryInsight(
                riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 10, distinctDays: 5, runnerUpCount: 6),
                confidence: .tentative, loggingConsistency: .stable, dataState: .sufficient,
                comparison: nil,
                evidence: InsightEvidence(totalEvents: 35, observationSpanDays: 16, loggedDays: 12,
                                          bucketCounts: [0, 0, 1, 1, 2, 3, 3, 6, 10, 5, 3, 1], bucketHours: 2))

        case .establishedWindow, .offerVisible, .prepared, .notificationUnavailable, .minimal:
            return RecoveryInsight(
                riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
                confidence: .established, loggingConsistency: .stable, dataState: .sufficient,
                comparison: nil,
                evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
                                          bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))

        case .unstableLogging:
            return RecoveryInsight(
                riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
                confidence: .established, loggingConsistency: .unstable, dataState: .sufficient,
                comparison: nil,
                evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 9,
                                          bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))

        case .comparisonVisible:
            return RecoveryInsight(
                riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
                confidence: .established, loggingConsistency: .stable, dataState: .sufficient,
                comparison: PreparednessComparison(preparedResisted: 6, preparedTotal: 8,
                                                   unpreparedResisted: 9, unpreparedTotal: 20),
                evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
                                          bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
        }
    }

    /// Testing seam: build a state with an explicit insight, scheduler, and
    /// stores so the Offer → Act machine can be exercised deterministically while
    /// `RecoveryEngine` is still stubbed. DEBUG-only — never used by production.
    static func previewForTesting(insight: RecoveryInsight,
                                  preferences: RecoveryPreferences = InMemoryRecoveryPreferences(),
                                  preparationStore: PreparationStore = InMemoryPreparationStore(),
                                  scheduler: PreparationScheduling = NoopPreparationScheduler()) -> RecoveryState {
        let state = RecoveryState(puffStore: InMemoryPuffStore(),
                                  cravingStore: InMemoryCravingStore(),
                                  preferences: preferences,
                                  preparationStore: preparationStore,
                                  scheduler: scheduler)
        state.insight = insight
        return state
    }

    private static func previewPreparation(state: PreparationState) -> Preparation {
        let now = Date()
        return Preparation(createdAt: now,
                           windowStartHour: 16, windowEndHour: 18,
                           targetFireDate: now.addingTimeInterval(3 * 3600),
                           durationMinutes: DelayDuration.standard.minutes,
                           state: state)
    }
}
#endif
