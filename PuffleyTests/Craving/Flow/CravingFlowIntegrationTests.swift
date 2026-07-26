import XCTest
@testable import Puffley

/// Flow-level integration coverage for the reworked craving flow (craving-
/// recommendation contract §4, §5, §7). Complements, rather than repeats,
/// `CravingStateTests` and `CravingMachineInvariantTests`: where those prove each
/// transition and the M5 cap, this file walks whole journeys the way
/// `CravingFlowView` drives them — recommendation → run → outcome → close,
/// escalation across rounds, and the offline "Talk it through" seam — and checks
/// the single persisted episode `Craving` coming out the other end carries
/// exactly the learning fields and outcome the journey implies.
private actor NotificationSpy: DelayNotificationScheduling {
    private(set) var authorizationRequestCount = 0
    private(set) var scheduled: [(cravingID: UUID, fireDate: Date)] = []
    private(set) var cancelled: [UUID] = []

    func requestAuthorizationIfNeeded() async { authorizationRequestCount += 1 }
    func scheduleCompletion(cravingID: UUID, at fireDate: Date) async { scheduled.append((cravingID, fireDate)) }
    func cancel(cravingID: UUID) async { cancelled.append(cravingID) }
}

private func waitUntil(timeout: TimeInterval = 2, _ condition: @Sendable () async -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        if await condition() { return }
        if Date() >= deadline { return }
        await Task.yield()
    }
}

@MainActor
final class CravingFlowIntegrationTests: XCTestCase {

    private let referenceDate = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01 00:00:00 UTC

    // MARK: - Full happy path: recommend → run delay → it passed → close → done

    func testFullDelayJourneyFromRecommendationThroughTickToResistedClose() throws {
        final class ClockBox { var date: Date; init(_ d: Date) { date = d } }
        let clockBox = ClockBox(referenceDate)
        let store = InMemoryCravingStore()
        let state = CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { clockBox.date })

        XCTAssertEqual(state.phase, .recommendation, "a fresh flow opens on the recommendation")
        XCTAssertEqual(state.recommendation.kind, .delay(minutes: 5))

        state.startRecommended()
        XCTAssertEqual(state.phase, .running)
        XCTAssertEqual(state.remaining, 5 * 60)

        clockBox.date = referenceDate.addingTimeInterval(2 * 60)
        state.tick()
        XCTAssertEqual(state.phase, .running, "still running at 2 of 5 minutes")
        XCTAssertEqual(state.remaining, 3 * 60)

        clockBox.date = referenceDate.addingTimeInterval(5 * 60)
        state.tick()
        XCTAssertEqual(state.phase, .outcome, "flips to outcome exactly at the full duration")

        state.recordPassed()
        XCTAssertEqual(state.phase, .closed)
        state.finish()
        XCTAssertTrue(state.isFinished)

        let craving = try XCTUnwrap(store.all().first)
        XCTAssertEqual(craving.startedAt, referenceDate)
        XCTAssertEqual(craving.endedAt, referenceDate.addingTimeInterval(5 * 60))
        XCTAssertEqual(craving.outcome, .resisted)
        XCTAssertEqual(craving.recommendedKind, .delay(minutes: 5))
        XCTAssertEqual(craving.usedKind, .delay(minutes: 5))
        XCTAssertFalse(craving.didEscalate)
        XCTAssertEqual(craving.wasAccepted, true)
    }

    // MARK: - Escalation journey persists ONE episode with the escalated used kind

    func testEscalatedJourneyPersistsOneEpisodeWithTheAlternateUsedKindAndOutcome() throws {
        let store = InMemoryCravingStore()
        let state = CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { self.referenceDate })

        state.startRecommended()            // step 0: delay(5)
        state.finishRunningRound()
        state.stillCraving()                // → escalation, step 1
        XCTAssertEqual(state.phase, .escalation)
        let alternate = state.recommendation.kind
        if case .delay = alternate { XCTFail("step-1 alternate must be a different modality") }

        state.startRecommended()            // run the alternate
        state.finishRunningRound()
        state.recordVaped()                 // resolve at the escalated round
        XCTAssertEqual(state.phase, .closed)
        XCTAssertEqual(state.afterLapseLine, RecommendationCopy.afterLapseReframe())

        let all = try store.all()
        XCTAssertEqual(all.count, 1, "one Craving for the whole escalated episode")
        let craving = try XCTUnwrap(all.first)
        XCTAssertEqual(craving.outcome, .gaveIn)
        XCTAssertEqual(craving.recommendedKind, .delay(minutes: 5), "the step-0 recommendation is what was recommended")
        XCTAssertEqual(craving.usedKind, alternate, "usedKind is the kind running when the episode resolved")
        XCTAssertTrue(craving.didEscalate)
        XCTAssertEqual(craving.wasAccepted, false, "escalated to a different kind ⇒ not accepted")
    }

    // MARK: - Backgrounding a delay round through to a persisted outcome

    func testBackgroundedPastTheDelayThenRecordPersistsACompletedEpisode() throws {
        final class ClockBox { var date: Date; init(_ d: Date) { date = d } }
        let clockBox = ClockBox(referenceDate)
        let store = InMemoryCravingStore()
        let state = CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { clockBox.date })
        state.startRecommended()

        let returnedAt = referenceDate.addingTimeInterval(5 * 60 + 41 * 60)
        clockBox.date = returnedAt
        state.tick()
        XCTAssertEqual(state.phase, .outcome)
        XCTAssertEqual(state.remaining, 0)

        state.recordPassed()
        let craving = try XCTUnwrap(store.all().first)
        XCTAssertEqual(craving.outcome, .resisted)
        XCTAssertEqual(craving.endedAt, returnedAt, "endedAt is stamped at resolve, from the clock at that moment")
    }

    // MARK: - Non-punitive: the two terminal outcomes are handled symmetrically

    /// `CravingOutcome` is exactly {resisted, gaveIn} — an exhaustive switch is a
    /// compile-time guarantee that a third/ranked case can't be added silently.
    func testCravingOutcomeHasExactlyTwoCasesAndNeitherIsSpecialCased() {
        func describe(_ outcome: CravingOutcome) -> String {
            switch outcome {
            case .resisted: return "resisted"
            case .gaveIn: return "gaveIn"
            }
        }
        XCTAssertEqual(describe(.resisted), "resisted")
        XCTAssertEqual(describe(.gaveIn), "gaveIn")
    }

    func testBothTerminalOutcomesResolveWithIdenticalStructuralHandling() throws {
        for outcome: CravingOutcome in [.resisted, .gaveIn] {
            let store = InMemoryCravingStore()
            let state = CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { self.referenceDate })
            state.startRecommended()
            state.finishRunningRound()

            if outcome == .resisted { state.recordPassed() } else { state.recordVaped() }

            let craving = try XCTUnwrap(store.all().first, "\(outcome)")
            XCTAssertEqual(craving.outcome, outcome)
            XCTAssertEqual(craving.endedAt, referenceDate, "\(outcome): endedAt stamped identically")
            XCTAssertEqual(state.phase, .closed, "\(outcome): both reach the same compassionate close")
            XCTAssertEqual(state.interactionCount, 1, "\(outcome): both cost exactly one interaction")
        }
    }

    // MARK: - Final support → Talk it through composes offline, then closes (M1/M2)

    func testFinalSupportTalkItThroughComposesOfflineThenReachesClose() async throws {
        let store = InMemoryCravingStore()
        let state = CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { self.referenceDate })

        state.startRecommended(); state.finishRunningRound(); state.stillCraving()
        state.startRecommended(); state.finishRunningRound(); state.stillCraving()
        XCTAssertEqual(state.phase, .finalSupport)

        state.chooseTalkItThrough()
        // `talkItThroughLine` is @MainActor state; poll inline (this method is
        // @MainActor) rather than through the Sendable `waitUntil` closure.
        let deadline = Date().addingTimeInterval(2)
        while state.talkItThroughLine == nil && Date() < deadline { await Task.yield() }
        XCTAssertNotNil(state.talkItThroughLine, "offline fixture always returns a line (M1)")

        state.closeTalkItThrough()
        XCTAssertEqual(state.phase, .closed)
        XCTAssertNil(try store.all().first?.outcome, "reaching final support records no passed/vaped outcome")
        XCTAssertEqual(state.interactionCount, 3, "two still-cravings + the final choice — the invariant ceiling")
    }

    // MARK: - Notification denial, at the flow level, with the real no-op scheduler

    func testFullDelayFlowSucceedsWithTheRealNoopNotificationScheduler() throws {
        let store = InMemoryCravingStore()
        let state = CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { self.referenceDate })

        state.startRecommended()
        XCTAssertEqual(state.phase, .running, "start must not block on authorization even with zero infrastructure")
        state.finishRunningRound()
        state.recordPassed()
        XCTAssertEqual(state.phase, .closed)
        XCTAssertEqual(try store.all().first?.outcome, .resisted)
    }

    /// A delay round schedules and later cancels its completion, off the
    /// synchronous phase transitions.
    func testDelayNotificationIsScheduledThenCancelledWithoutBlockingTheFlow() async throws {
        let spy = NotificationSpy()
        let store = InMemoryCravingStore()
        let state = CravingState(store: store, notifications: spy, clock: { self.referenceDate })

        state.startRecommended()
        XCTAssertEqual(state.phase, .running)
        await waitUntil { await spy.scheduled.count == 1 }
        let id = await spy.scheduled.first!.cravingID

        state.finishRunningRound()
        XCTAssertEqual(state.phase, .outcome)
        await waitUntil { await spy.cancelled.contains(id) }
        let cancelled = await spy.cancelled.contains(id)
        XCTAssertTrue(cancelled, "leaving the delay round cancels its scheduled completion")
    }
}
