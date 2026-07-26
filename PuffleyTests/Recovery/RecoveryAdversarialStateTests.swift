import XCTest
@testable import Puffley

/// A scheduler that suspends inside `schedule(...)` until the test releases it,
/// so the Offer → Act race (cancel while a slow schedule is in flight) is
/// exercised deterministically rather than with sleeps.
private actor GatedScheduler: PreparationScheduling {
    private let placesReminder: Bool
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var scheduleCallCount = 0
    private(set) var cancelled: [UUID] = []

    init(placesReminder: Bool) { self.placesReminder = placesReminder }

    func requestAuthorizationIfNeeded() async {}

    func schedule(preparationID: UUID, fireDate: Date, durationMinutes: Int) async -> Bool {
        scheduleCallCount += 1
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            self.continuation = c
        }
        return placesReminder
    }

    func cancel(preparationID: UUID) async { cancelled.append(preparationID) }

    /// Whether `schedule` is currently suspended waiting for a release.
    func isWaiting() -> Bool { continuation != nil }
    func release() { continuation?.resume(); continuation = nil }
}

/// Records scheduling without blocking — for repeated-preparation probing.
private actor CountingScheduler: PreparationScheduling {
    private let placesReminder: Bool
    private(set) var scheduleCallCount = 0
    init(placesReminder: Bool) { self.placesReminder = placesReminder }
    func requestAuthorizationIfNeeded() async {}
    func schedule(preparationID: UUID, fireDate: Date, durationMinutes: Int) async -> Bool {
        scheduleCallCount += 1
        return placesReminder
    }
    func cancel(preparationID: UUID) async {}
}

@MainActor
private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () async -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        if await condition() { return }
        if Date() >= deadline { return }
        await Task.yield()
    }
}

/// Agent C — adversarial validation of the consented Offer → Act state machine
/// (contract §0, §4, §5, §12): decline is inert, disableOffers persists, accept
/// resolves honestly, minimal opts out, a cancel mid-flight never resurrects the
/// pre-arm, and repeated accepts don't leave a broken multi-armed state.
@MainActor
final class RecoveryAdversarialStateTests: XCTestCase {

    private func windowInsight() -> RecoveryInsight {
        RecoveryInsight(
            riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
            confidence: .established, loggingConsistency: .stable, dataState: .sufficient,
            comparison: nil,
            evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
                                      bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
    }

    // MARK: - Minimal mode suppresses the offer entirely (contract §4)

    func testMinimalMode_NoOfferEvenWithWindow() {
        let prefs = InMemoryRecoveryPreferences(mode: .minimal, offersEnabled: true)
        let state = RecoveryState.previewForTesting(insight: windowInsight(), preferences: prefs)
        XCTAssertFalse(state.showsOffer, "minimal mode never surfaces the offer")
    }

    // MARK: - Decline is inert (contract §5)

    func testDecline_ChangesNothingDurable() {
        let store = InMemoryPreparationStore()
        let prefs = InMemoryRecoveryPreferences(mode: .factual, offersEnabled: true)
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preferences: prefs, preparationStore: store)
        state.decline()
        XCTAssertFalse(state.showsOffer)
        XCTAssertNil(state.activePreparation)
        XCTAssertEqual(try store.all().count, 0, "decline persists nothing")
        XCTAssertTrue(prefs.offersEnabled, "decline leaves offers enabled")
        XCTAssertEqual(prefs.mode, .factual, "decline leaves mode untouched")
    }

    // MARK: - disableOffers persists (contract §4)

    func testDisableOffers_Persists() {
        let prefs = InMemoryRecoveryPreferences(mode: .factual, offersEnabled: true)
        let state = RecoveryState.previewForTesting(insight: windowInsight(), preferences: prefs)
        state.disableOffers()
        XCTAssertFalse(state.offersEnabled)
        XCTAssertFalse(prefs.offersEnabled, "disable is written through to preferences")
        XCTAssertFalse(state.showsOffer)
    }

    // MARK: - Accept resolves honestly on both permission arms

    func testAccept_ReachesScheduled_WhenReminderPlaced() async {
        let scheduler = CountingScheduler(placesReminder: true)
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store, scheduler: scheduler)
        state.accept()
        XCTAssertTrue(state.showsPrepared, "prepared immediately, before the async result")
        await waitUntil { state.activePreparation?.state == .scheduled }
        XCTAssertEqual(state.activePreparation?.state, .scheduled)
        XCTAssertEqual(try store.all().filter { $0.state == .scheduled }.count, 1)
    }

    func testAccept_ReachesNotificationUnavailable_WithNoopScheduler() async {
        // NoopPreparationScheduler always reports "no reminder placed" (denied path).
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store,
                                                    scheduler: NoopPreparationScheduler())
        state.accept()
        await waitUntil { state.activePreparation?.state == .notificationUnavailable }
        XCTAssertEqual(state.activePreparation?.state, .notificationUnavailable,
                       "denied permission degrades to notificationUnavailable, not a dead end")
        XCTAssertTrue(state.showsPrepared, "the manual delay path stays available")
    }

    // MARK: - Cancel during a slow schedule must NOT resurrect the pre-arm

    func testCancelDuringSlowSchedule_DoesNotResurrect() async {
        let scheduler = GatedScheduler(placesReminder: true)
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store, scheduler: scheduler)
        state.accept()
        // Wait until the fire-and-forget Task is suspended inside schedule(...).
        await waitUntil { await scheduler.isWaiting() }
        XCTAssertEqual(state.activePreparation?.state, .scheduled, "optimistic scheduled state before resolution")

        // Cancel while the schedule is still in flight.
        state.cancelPreparation()
        XCTAssertNil(state.activePreparation, "cancel clears the active pre-arm at once")

        // Now let the slow schedule complete — it must NOT revive the preparation.
        await scheduler.release()
        // Give the resumed Task a chance to (not) resurrect anything.
        for _ in 0..<50 { await Task.yield() }

        XCTAssertNil(state.activePreparation, "a completed schedule must never resurrect a cancelled pre-arm")
        let states = try? store.all().map(\.state)
        XCTAssertEqual(states, [.cancelled], "the sole record is cancelled, never flipped back to scheduled")
    }

    // MARK: - Repeated preparation must not leave two active scheduled pre-arms

    func testAcceptTwice_DoesNotLeaveTwoActiveScheduledPrearms() async {
        // Contract §12 ("accepting twice doesn't leave two active scheduled
        // pre-arms in a broken state"). `accept()` is idempotent: while a pre-arm
        // is already active, a second accept (a rapid double-tap, or a caller
        // that bypasses the `showsOffer` gate) is a no-op — no second Preparation,
        // no duplicate notification, no orphaned pre-arm.
        let scheduler = CountingScheduler(placesReminder: true)
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store, scheduler: scheduler)
        state.accept()
        state.accept()

        // Let any scheduled Tasks run; the count must settle at exactly one.
        await waitUntil { await scheduler.scheduleCallCount >= 1 }
        for _ in 0..<50 { await Task.yield() }

        let all = (try? store.all()) ?? []
        let activeScheduled = all.filter {
            $0.state == .scheduled || $0.state == .notificationUnavailable
        }.count
        let scheduleCalls = await scheduler.scheduleCallCount

        XCTAssertEqual(all.count, 1, "a second accept must not append another Preparation")
        XCTAssertEqual(activeScheduled, 1, "exactly one active pre-arm should exist; found \(activeScheduled)")
        XCTAssertEqual(scheduleCalls, 1, "exactly one notification should have been scheduled; found \(scheduleCalls)")
        XCTAssertNotNil(state.activePreparation)
    }

    // MARK: - Accept without a window is a no-op

    func testAcceptWithoutWindow_IsNoOp() {
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: .empty, preparationStore: store)
        state.accept()
        XCTAssertNil(state.activePreparation)
        XCTAssertEqual(try store.all().count, 0)
    }
}
