import XCTest
@testable import Puffley

/// The understanding text path through `CravingState` (craving-understanding
/// contract §2/§3): the on-device provider produces a reflection + structured
/// trigger, the trigger is stamped on the episode, crisis input routes to
/// resources, and the raw words are never persisted (U6).
@MainActor
final class UnderstandingStateTests: XCTestCase {

    private let ref = Date(timeIntervalSince1970: 1_704_110_400)

    private func makeState(store: CravingStore = InMemoryCravingStore()) -> CravingState {
        CravingState(store: store, notifications: NoopNotificationScheduler(), clock: { self.ref })
    }

    private func waitForMessage(_ state: CravingState, timeout: TimeInterval = 2) async {
        let deadline = Date().addingTimeInterval(timeout)
        while state.understandingMessage == nil && !state.showCrisisResources && Date() < deadline {
            await Task.yield()
        }
    }

    func testSubmitProducesAReflectionAndCapturesTheTriggerOnDevice() async {
        let store = InMemoryCravingStore()
        let state = makeState(store: store)
        XCTAssertTrue(state.offersUnderstanding)

        state.submitUnderstanding("my friends are vaping")
        await waitForMessage(state)

        XCTAssertNotNil(state.understandingMessage)
        XCTAssertFalse(state.offersUnderstanding, "not offered again once a reflection is shown")

        // The trigger is stamped onto the episode Craving when it starts.
        state.startRecommended()
        state.finishRunningRound()
        state.recordPassed()
        let stored = (try? store.all())?.first
        XCTAssertEqual(stored?.triggerCategory, .social)
        XCTAssertEqual(stored?.triggerSource, .onDevice)
    }

    func testCrisisInputRoutesToResourcesAndSuppressesCoaching() async {
        let state = makeState()
        state.submitUnderstanding("I want to kill myself")
        XCTAssertTrue(state.showCrisisResources, "explicit self-harm → crisis resources")
        XCTAssertNil(state.understandingMessage, "no craving coaching on the crisis path")
        XCTAssertFalse(state.isUnderstanding)
        state.dismissCrisisResources()
        XCTAssertFalse(state.showCrisisResources)
    }

    func testUnknownInputStillRecordsThatUnderstandingWasUsed() async {
        let store = InMemoryCravingStore()
        let state = makeState(store: store)
        state.submitUnderstanding("zxcv qwerty asdf")
        await waitForMessage(state)
        state.startRecommended(); state.finishRunningRound(); state.recordPassed()
        let stored = (try? store.all())?.first
        XCTAssertNil(stored?.triggerCategory, "no clear trigger")
        XCTAssertEqual(stored?.triggerSource, .onDevice, "but understanding was used")
    }

    func testEmptyOrWhitespaceIsTreatedAsSkip() async {
        let state = makeState()
        state.submitUnderstanding("   \n ")
        XCTAssertNil(state.understandingMessage)
        XCTAssertFalse(state.showCrisisResources)
        XCTAssertTrue(state.offersUnderstanding)
    }

    func testOnDeviceNeverRefinesTheMove() async {
        // On-device confidence is capped at medium, so the move is unchanged.
        let state = makeState()
        let before = state.recommendation
        state.submitUnderstanding("I'm at a party drinking with friends")
        await waitForMessage(state)
        XCTAssertEqual(state.recommendation, before, "on-device path must not change the move")
    }
}

/// The SwiftData mapping round-trips the structured trigger and defaults cleanly;
/// raw words have no column to live in (U6).
final class UnderstandingPersistenceTests: XCTestCase {

    func testTriggerRoundTripsThroughTheModel() {
        let model = CravingModel()
        let craving = Craving(timestamp: .init(timeIntervalSince1970: 1), delayMinutes: 5,
                              startedAt: .init(timeIntervalSince1970: 1),
                              triggerCategory: .alcohol, triggerSource: .claude)
        model.apply(craving)
        XCTAssertEqual(model.triggerCategoryRawValue, "alcohol")
        XCTAssertEqual(model.triggerSourceRawValue, "claude")
        XCTAssertEqual(model.asCraving.triggerCategory, .alcohol)
        XCTAssertEqual(model.asCraving.triggerSource, .claude)
    }

    func testDefaultsAreCleanForExistingRows() {
        let empty = CravingModel()
        XCTAssertNil(empty.asCraving.triggerCategory)
        XCTAssertEqual(empty.asCraving.triggerSource, .none)
    }
}
