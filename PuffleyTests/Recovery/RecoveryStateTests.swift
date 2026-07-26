import XCTest
@testable import Puffley

/// Records `PreparationScheduling` calls and reports a configurable outcome, so
/// both the "reminder placed" and "permission denied" arms of the Offer → Act
/// machine are exercised. An actor because `RecoveryState`'s fire-and-forget
/// `Task`s call it off the `@MainActor` side.
private actor SchedulerSpy: PreparationScheduling {
    private let placesReminder: Bool
    private(set) var authorizationRequestCount = 0
    private(set) var scheduled: [(id: UUID, fireDate: Date, minutes: Int)] = []
    private(set) var cancelled: [UUID] = []

    init(placesReminder: Bool) { self.placesReminder = placesReminder }

    func requestAuthorizationIfNeeded() async { authorizationRequestCount += 1 }
    func schedule(preparationID: UUID, fireDate: Date, durationMinutes: Int) async -> Bool {
        scheduled.append((preparationID, fireDate, durationMinutes))
        return placesReminder
    }
    func cancel(preparationID: UUID) async { cancelled.append(preparationID) }
}

/// Polls an async condition instead of sleeping, so waiting on the fire-and-
/// forget scheduling `Task` never flakes.
@MainActor
private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () async -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        if await condition() { return }
        if Date() >= deadline { return }
        await Task.yield()
    }
}

@MainActor
final class RecoveryStateTests: XCTestCase {

    private func windowInsight() -> RecoveryInsight {
        RecoveryInsight(
            riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
            confidence: .established, loggingConsistency: .stable, dataState: .sufficient,
            comparison: nil,
            evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
                                      bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
    }

    // MARK: offer visibility

    func testOfferVisibleWhenWindowPresentAndOffersEnabled() {
        let state = RecoveryState.previewForTesting(insight: windowInsight())
        XCTAssertTrue(state.showsOffer)
        XCTAssertFalse(state.showsPrepared)
    }

    func testNoOfferWithoutWindow() {
        let state = RecoveryState.previewForTesting(insight: .empty)
        XCTAssertFalse(state.showsOffer)
    }

    // MARK: accept → prepared (reminder placed)

    func testAcceptSchedulesAndReachesScheduledState() async throws {
        let spy = SchedulerSpy(placesReminder: true)
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store, scheduler: spy)

        state.accept()

        // Prepared immediately, offer gone.
        XCTAssertNotNil(state.activePreparation)
        XCTAssertFalse(state.showsOffer)
        XCTAssertTrue(state.showsPrepared)

        await waitUntil { await spy.scheduled.count == 1 }
        await waitUntil { state.activePreparation?.state == .scheduled }

        XCTAssertEqual(state.activePreparation?.state, .scheduled)
        XCTAssertEqual(try store.all().count, 1)
        let placed = await spy.scheduled
        XCTAssertEqual(placed.first?.minutes, state.selectedDuration.minutes)
        let authCount = await spy.authorizationRequestCount
        XCTAssertEqual(authCount, 1)
    }

    // MARK: accept → notificationUnavailable (permission denied)

    func testAcceptRecordsNotificationUnavailableWhenReminderNotPlaced() async throws {
        let spy = SchedulerSpy(placesReminder: false)
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store, scheduler: spy)

        state.accept()
        await waitUntil { state.activePreparation?.state == .notificationUnavailable }

        XCTAssertEqual(state.activePreparation?.state, .notificationUnavailable)
        // Still prepared — the manual delay path is preserved, not a dead end.
        XCTAssertTrue(state.showsPrepared)
        XCTAssertEqual(try store.all().first?.state, .notificationUnavailable)
    }

    func testAcceptWithoutWindowIsNoOp() {
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: .empty, preparationStore: store)
        state.accept()
        XCTAssertNil(state.activePreparation)
        XCTAssertEqual(try store.all().count, 0)
    }

    // MARK: decline is inert (contract §5)

    func testDeclineChangesNothingDurable() {
        let store = InMemoryPreparationStore()
        let prefs = InMemoryRecoveryPreferences(mode: .factual, offersEnabled: true)
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preferences: prefs, preparationStore: store)

        state.decline()

        XCTAssertFalse(state.showsOffer)             // hidden for the session…
        XCTAssertNil(state.activePreparation)         // …but nothing prepared
        XCTAssertEqual(try store.all().count, 0)      // no persistence
        XCTAssertTrue(prefs.offersEnabled)            // offers still enabled
        XCTAssertEqual(prefs.mode, .factual)          // mode untouched
    }

    // MARK: disable offers / mode

    func testDisableOffersPersistsAndHidesOffer() {
        let prefs = InMemoryRecoveryPreferences(mode: .factual, offersEnabled: true)
        let state = RecoveryState.previewForTesting(insight: windowInsight(), preferences: prefs)

        state.disableOffers()

        XCTAssertFalse(state.offersEnabled)
        XCTAssertFalse(prefs.offersEnabled)
        XCTAssertFalse(state.showsOffer)
    }

    func testSetMinimalModeWritesThroughAndHidesOffer() {
        let prefs = InMemoryRecoveryPreferences(mode: .factual, offersEnabled: true)
        let state = RecoveryState.previewForTesting(insight: windowInsight(), preferences: prefs)

        state.setMode(.minimal)

        XCTAssertEqual(state.mode, .minimal)
        XCTAssertEqual(prefs.mode, .minimal)
        XCTAssertFalse(state.showsOffer)              // minimal suppresses the offer
    }

    // MARK: cancel

    func testCancelPreparationClearsActiveAndMarksCancelled() async throws {
        let spy = SchedulerSpy(placesReminder: true)
        let store = InMemoryPreparationStore()
        let state = RecoveryState.previewForTesting(insight: windowInsight(),
                                                    preparationStore: store, scheduler: spy)

        state.accept()
        await waitUntil { state.activePreparation?.state == .scheduled }

        state.cancelPreparation()

        XCTAssertNil(state.activePreparation)
        await waitUntil { await spy.cancelled.count == 1 }
        let cancelled = await spy.cancelled
        XCTAssertEqual(cancelled.count, 1)
        XCTAssertEqual(try store.all().first?.state, .cancelled)
    }
}
