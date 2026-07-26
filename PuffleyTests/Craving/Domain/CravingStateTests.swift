import XCTest
@testable import Puffley

/// Records every call made through `DelayNotificationScheduling`, standing in for
/// "permission denied" scenarios — an actor so the async fire-and-forget `Task`s
/// inside `CravingState` can write to it safely while a test awaits its state
/// from the `@MainActor` side.
private actor NotificationSpy: DelayNotificationScheduling {
    private(set) var authorizationRequestCount = 0
    private(set) var scheduled: [(cravingID: UUID, fireDate: Date)] = []
    private(set) var cancelled: [UUID] = []

    func requestAuthorizationIfNeeded() async { authorizationRequestCount += 1 }
    func scheduleCompletion(cravingID: UUID, at fireDate: Date) async { scheduled.append((cravingID, fireDate)) }
    func cancel(cravingID: UUID) async { cancelled.append(cravingID) }
}

/// Polls an async condition rather than sleeping, so waiting for a fire-and-
/// forget `Task` isn't a source of flakiness.
private func waitUntil(timeout: TimeInterval = 2, _ condition: @Sendable () async -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        if await condition() { return }
        if Date() >= deadline { return }
        await Task.yield()
    }
}

/// Unit coverage for the reworked craving state machine (craving-recommendation
/// contract §4, §5, §7). Ports every behaviour the previous two-outcome flow
/// asserted onto the new machine — one `Craving` per episode, the learning
/// fields, the three-outcome branch, capped escalation, final support — and adds
/// the offline "Talk it through" seam. The M5 ≤ 3-interaction invariant has its
/// own exhaustive file (`CravingMachineInvariantTests`).
@MainActor
final class CravingStateTests: XCTestCase {

    private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400)

    private func makeState(store: CravingStore = InMemoryCravingStore(),
                           notifications: DelayNotificationScheduling = NoopNotificationScheduler(),
                           clock: @escaping () -> Date,
                           startedFromPreparation: Bool = false,
                           presetDuration: DelayDuration? = nil,
                           onAskAFriend: @escaping () -> Void = {},
                           onPrepareForTomorrow: @escaping () -> Void = {},
                           canPrepareForTomorrow: @escaping () -> Bool = { false }) -> CravingState {
        CravingState(store: store, notifications: notifications, clock: clock,
                     startedFromPreparation: startedFromPreparation, presetDuration: presetDuration,
                     onAskAFriend: onAskAFriend, onPrepareForTomorrow: onPrepareForTomorrow,
                     canPrepareForTomorrow: canPrepareForTomorrow)
    }

    // MARK: - init / recommendation

    func testInitialPhaseIsRecommendationAndNothingHasHappenedYet() {
        let state = makeState(clock: { self.referenceDate })
        XCTAssertEqual(state.phase, .recommendation)
        XCTAssertEqual(state.escalationStep, 0)
        XCTAssertEqual(state.interactionCount, 0)
        XCTAssertFalse(state.isFinished)
    }

    /// With no history the engine defaults to the safe 5-minute delay (§2).
    func testStep0RecommendationOnEmptyHistoryIsTheSafeDefaultDelay() {
        let state = makeState(clock: { self.referenceDate })
        XCTAssertEqual(state.recommendation.kind, .delay(minutes: 5))
        XCTAssertEqual(state.recommendation.confidence, .defaulting)
    }

    /// A pre-arm launch pins step 0 to the tapped delay length (prepared flow).
    func testPreparedLaunchPresetsTheDelayLength() {
        let state = makeState(clock: { self.referenceDate }, startedFromPreparation: true, presetDuration: .ten)
        XCTAssertEqual(state.recommendation.kind, .delay(minutes: 10))
    }

    /// "Other options" excludes the exact recommended kind and offers both
    /// primaries plus the Tiny Actions.
    func testOtherOptionsOffersDifferentKinds() {
        let state = makeState(clock: { self.referenceDate }) // recommends .delay(5)
        XCTAssertFalse(state.otherOptions.contains(.delay(minutes: 5)))
        XCTAssertTrue(state.otherOptions.contains(.hold))
        XCTAssertTrue(state.otherOptions.contains(where: { if case .tinyAction = $0 { return true }; return false }))
    }

    // MARK: - starting a run (one Craving per episode, learning fields)

    func testStartRecommendedOpensExactlyOneCravingStampedWithLearningFields() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })

        state.startRecommended()

        XCTAssertEqual(state.phase, .running)
        let all = try store.all()
        XCTAssertEqual(all.count, 1)
        let craving = try XCTUnwrap(all.first)
        XCTAssertEqual(craving.startedAt, referenceDate)
        XCTAssertEqual(craving.recommendedKind, .delay(minutes: 5))
        XCTAssertEqual(craving.usedKind, .delay(minutes: 5))
        XCTAssertFalse(craving.didEscalate)
        XCTAssertEqual(craving.wasAccepted, true, "used the recommended kind ⇒ accepted (derived)")
    }

    func testStartWithADifferentKindKeepsRecommendedKindButChangesUsedKind() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })

        state.start(kind: .hold)

        let craving = try XCTUnwrap(store.all().first)
        XCTAssertEqual(craving.recommendedKind, .delay(minutes: 5), "step-0 recommendation is recorded regardless of the pick")
        XCTAssertEqual(craving.usedKind, .hold)
        XCTAssertEqual(craving.wasAccepted, false, "picked a different kind ⇒ not accepted")
    }

    func testWasPreparedIsStampedFromPreparation() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate }, startedFromPreparation: true, presetDuration: .five)
        state.startRecommended()
        XCTAssertTrue(try XCTUnwrap(store.all().first).wasPrepared)
    }

    // MARK: - timed delay running (rule 2)

    func testDelayTickDoesNotFlipBeforeZeroAndFlipsToOutcomeAtZero() {
        final class ClockBox { var date: Date; init(_ d: Date) { date = d } }
        let clockBox = ClockBox(referenceDate)
        let state = makeState(clock: { clockBox.date }) // recommends .delay(5)
        state.startRecommended()
        XCTAssertTrue(state.isTimedRunning)

        clockBox.date = referenceDate.addingTimeInterval(60)
        state.tick()
        XCTAssertEqual(state.remaining, 4 * 60)
        XCTAssertEqual(state.phase, .running)

        clockBox.date = referenceDate.addingTimeInterval(5 * 60)
        state.tick()
        XCTAssertEqual(state.phase, .outcome)
        XCTAssertTrue(state.isComplete)
        XCTAssertEqual(state.remaining, 0)
    }

    func testBackgroundedPastTheFullDelayCompletesOnASingleTick() {
        final class ClockBox { var date: Date; init(_ d: Date) { date = d } }
        let clockBox = ClockBox(referenceDate)
        let state = makeState(clock: { clockBox.date })
        state.startRecommended()

        clockBox.date = referenceDate.addingTimeInterval(5 * 60 + 120)
        state.tick()
        XCTAssertEqual(state.phase, .outcome)
        XCTAssertTrue(state.isComplete)
    }

    /// The delay's "I'm done waiting" routes to the outcome prompt without
    /// recording any outcome.
    func testFinishRunningRoundRoutesToOutcomeWithoutRecording() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        state.startRecommended()

        state.finishRunningRound()

        XCTAssertEqual(state.phase, .outcome)
        XCTAssertNil(try store.all().first?.outcome, "leaving a round is not an outcome")
        XCTAssertFalse(state.isFinished)
    }

    // MARK: - untimed kinds don't schedule

    func testHoldRunsUntimedAndSchedulesNoCompletion() async throws {
        let spy = NotificationSpy()
        let state = makeState(notifications: spy, clock: { self.referenceDate })
        state.start(kind: .hold)

        XCTAssertEqual(state.phase, .running)
        XCTAssertFalse(state.isTimedRunning)
        state.tick() // no-op for untimed
        XCTAssertEqual(state.phase, .running)

        // Give any (incorrect) scheduling Task a chance to run, then assert none did.
        await Task.yield()
        let scheduledCount = await spy.scheduled.count
        XCTAssertEqual(scheduledCount, 0, "untimed kinds must not schedule a completion notification")

        state.finishRunningRound()
        XCTAssertEqual(state.phase, .outcome)
    }

    func testDelaySchedulesACompletionNotification() async throws {
        let spy = NotificationSpy()
        let state = makeState(notifications: spy, clock: { self.referenceDate })
        state.startRecommended() // .delay(5)
        await waitUntil { await spy.authorizationRequestCount == 1 }
        await waitUntil { await spy.scheduled.count == 1 }
        let fire = await spy.scheduled.first?.fireDate
        XCTAssertEqual(fire, referenceDate.addingTimeInterval(5 * 60))
    }

    // MARK: - outcome (§5, C4)

    func testItPassedResolvesResistedAndMovesToClosed() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        state.startRecommended()
        state.finishRunningRound()

        state.recordPassed()

        XCTAssertEqual(state.phase, .closed)
        XCTAssertFalse(state.isFinished, "the close screen is shown; dismissal is a separate step")
        let craving = try XCTUnwrap(store.all().first)
        XCTAssertEqual(craving.outcome, .resisted)
        XCTAssertEqual(craving.endedAt, referenceDate)
        XCTAssertEqual(state.interactionCount, 1)
        XCTAssertNil(state.afterLapseLine)
    }

    func testIVapedResolvesGaveInWithAReframeLine() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        state.startRecommended()
        state.finishRunningRound()

        state.recordVaped()

        XCTAssertEqual(state.phase, .closed)
        XCTAssertEqual(try store.all().first?.outcome, .gaveIn)
        XCTAssertEqual(state.afterLapseLine, RecommendationCopy.afterLapseReframe())
        XCTAssertEqual(state.interactionCount, 1)
    }

    func testFinishThenDoneSetsIsFinished() {
        let state = makeState(clock: { self.referenceDate })
        state.startRecommended()
        state.finishRunningRound()
        state.recordPassed()
        XCTAssertFalse(state.isFinished)
        state.finish()
        XCTAssertTrue(state.isFinished)
    }

    // MARK: - still craving → capped escalation (§4, §5)

    func testStillCravingAdvancesToEscalationWithADifferentModality() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        state.startRecommended() // .delay(5)
        state.finishRunningRound()

        state.stillCraving()

        XCTAssertEqual(state.phase, .escalation)
        XCTAssertEqual(state.escalationStep, 1)
        XCTAssertEqual(state.interactionCount, 1)
        // The engine guarantees a different modality after a delay.
        if case .delay = state.recommendation.kind {
            XCTFail("escalation must not re-recommend the just-failed delay")
        }
        XCTAssertTrue(try XCTUnwrap(store.all().first).didEscalate)
    }

    func testTwoStillCravingsReachFinalSupportAtTheCap() {
        let state = makeState(clock: { self.referenceDate })
        state.startRecommended()
        state.finishRunningRound()
        state.stillCraving()            // step 0 → escalation (step 1)
        state.startRecommended()        // run the alternate
        state.finishRunningRound()
        state.stillCraving()            // step 1 → final support (cap)

        XCTAssertEqual(state.phase, .finalSupport)
        XCTAssertEqual(state.escalationStep, 2)
        XCTAssertEqual(state.interactionCount, 2)
    }

    /// One `Craving` for the whole episode, not one per round (contract §6).
    func testEscalationKeepsExactlyOneCravingForTheEpisode() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        state.startRecommended()
        state.finishRunningRound()
        state.stillCraving()
        state.startRecommended()
        state.finishRunningRound()

        XCTAssertEqual(try store.all().count, 1, "the episode is one Craving across escalation")
        let craving = try XCTUnwrap(store.all().first)
        XCTAssertTrue(craving.didEscalate)
        // usedKind reflects the kind running at the last round (the alternate).
        if case .delay = craving.usedKind { XCTFail("usedKind should be the escalated alternate, not the delay") }
    }

    // MARK: - final support (§7) — always the user's choice

    func testAskAFriendFiresTheInjectedClosureAndCloses() {
        var asked = false
        let state = makeState(clock: { self.referenceDate }, onAskAFriend: { asked = true })
        driveToFinalSupport(state)

        state.chooseAskAFriend()

        XCTAssertTrue(asked)
        XCTAssertEqual(state.phase, .closed)
        XCTAssertEqual(state.interactionCount, 3)
    }

    func testJustCloseGoesStraightToClosedWithNoOutcome() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        driveToFinalSupport(state)

        state.chooseJustClose()

        XCTAssertEqual(state.phase, .closed)
        XCTAssertNil(try store.all().first?.outcome, "reaching final support never records passed/vaped")
        XCTAssertEqual(try store.all().first?.endedAt, referenceDate, "the episode is still resolved (endedAt stamped)")
    }

    func testTalkItThroughShowsExactlyOneComposedLineOfflineThenCloses() async {
        let state = makeState(clock: { self.referenceDate })
        driveToFinalSupport(state)

        state.chooseTalkItThrough()
        XCTAssertEqual(state.phase, .talkItThrough)
        XCTAssertEqual(state.interactionCount, 3)

        // `talkItThroughLine` is @MainActor state; poll it inline (this method is
        // @MainActor) rather than through the Sendable `waitUntil` closure.
        let deadline = Date().addingTimeInterval(2)
        while state.talkItThroughLine == nil && Date() < deadline { await Task.yield() }
        XCTAssertNotNil(state.talkItThroughLine, "the offline fixture always composes one line (M1)")
        XCTAssertFalse(state.isTalkItThroughLoading)

        state.closeTalkItThrough()
        XCTAssertEqual(state.phase, .closed)
        XCTAssertEqual(state.interactionCount, 3, "the Close after Talk it through is not itself an interaction")
    }

    func testPrepareForTomorrowWhenAvailableSchedulesAndConfirmsWithoutDismissing() {
        var prepared = false
        let state = makeState(clock: { self.referenceDate },
                              onPrepareForTomorrow: { prepared = true },
                              canPrepareForTomorrow: { true })
        state.startRecommended()
        state.finishRunningRound()
        state.recordPassed()

        state.prepareForTomorrow()

        XCTAssertTrue(prepared, "the pre-arm closure fires when a window is available")
        XCTAssertEqual(state.prepareOutcome, .scheduled)
        XCTAssertFalse(state.isFinished, "prepare shows a confirmation; Done dismisses")

        state.finish()
        XCTAssertTrue(state.isFinished)
    }

    func testPrepareForTomorrowWhenUnavailableExplainsAndDoesNotSchedule() {
        var prepared = false
        // Default canPrepareForTomorrow == false: no window to prepare.
        let state = makeState(clock: { self.referenceDate }, onPrepareForTomorrow: { prepared = true })
        state.startRecommended()
        state.finishRunningRound()
        state.recordPassed()

        state.prepareForTomorrow()

        XCTAssertFalse(prepared, "nothing is scheduled when there is no window")
        XCTAssertEqual(state.prepareOutcome, .notYet)
        XCTAssertFalse(state.isFinished, "still a visible confirmation, never a silent dismiss")
    }

    // MARK: - notification denial is graceful (rule 5)

    func testFullDelayFlowCompletesWhenNotificationsAreNeverGranted() async throws {
        final class ClockBox { var date: Date; init(_ d: Date) { date = d } }
        let clockBox = ClockBox(referenceDate)
        let spy = NotificationSpy()
        let store = InMemoryCravingStore()
        let state = makeState(store: store, notifications: spy, clock: { clockBox.date })

        state.startRecommended()
        XCTAssertEqual(state.phase, .running, "start must not block on authorization")
        await waitUntil { await spy.scheduled.count == 1 }
        let id = await spy.scheduled.first?.cravingID

        clockBox.date = referenceDate.addingTimeInterval(5 * 60)
        state.tick()
        XCTAssertEqual(state.phase, .outcome)

        state.recordPassed()
        XCTAssertEqual(try store.all().first?.outcome, .resisted)
        await waitUntil { await spy.cancelled.contains(id!) }
        let cancelled = await spy.cancelled.contains(id!)
        XCTAssertTrue(cancelled)
    }

    // MARK: - dismissWithoutOutcome safety net (rule 4)

    func testDismissWithoutOutcomePersistsEndedAtLeavesOutcomeNilAndFinishes() throws {
        let store = InMemoryCravingStore()
        let state = makeState(store: store, clock: { self.referenceDate })
        state.startRecommended()

        state.dismissWithoutOutcome()

        XCTAssertTrue(state.isFinished)
        let craving = try XCTUnwrap(store.all().first)
        XCTAssertNil(craving.outcome, "dismissal is not an outcome (rule 4)")
        XCTAssertEqual(craving.endedAt, referenceDate)
    }

    // MARK: - two episodes are independent

    func testTwoSequentialEpisodesAreIndependentInTheStore() throws {
        let store = InMemoryCravingStore()
        let first = makeState(store: store, clock: { self.referenceDate })
        first.startRecommended()
        first.finishRunningRound()
        first.recordVaped()
        let firstID = try XCTUnwrap(store.all().first).id

        let second = makeState(store: store, clock: { self.referenceDate })
        second.startRecommended()
        second.finishRunningRound()
        second.recordPassed()

        let all = try store.all()
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.first(where: { $0.id == firstID })?.outcome, .gaveIn)
        XCTAssertEqual(all.filter { $0.outcome == .resisted }.count, 1)
        XCTAssertEqual(all.filter { $0.outcome == .gaveIn }.count, 1)
    }

    // MARK: - preview factories for every phase

    func testPreviewProducesEveryPhaseWithoutPersistence() {
        for phase: CravingState.Phase in [.recommendation, .running, .outcome, .escalation, .finalSupport, .talkItThrough, .closed] {
            let state = CravingState.preview(phase)
            XCTAssertEqual(state.phase, phase)
            XCTAssertFalse(state.isFinished)
        }
        XCTAssertEqual(CravingState.preview(.running, remaining: 123).remaining, 123)
    }

    // MARK: - helper

    /// Runs the shortest path to `.finalSupport`: two still-craving taps.
    private func driveToFinalSupport(_ state: CravingState) {
        state.startRecommended()
        state.finishRunningRound()
        state.stillCraving()
        state.startRecommended()
        state.finishRunningRound()
        state.stillCraving()
        XCTAssertEqual(state.phase, .finalSupport)
    }
}
