import XCTest
@testable import Puffley

/// `CravingActionService` (contract §2, §5): creating a craving always starts a
/// delay, recording an outcome is idempotent by id, and an unknown id is a real
/// error (never silently swallowed). Non-punitive by construction — `.gaveIn` is
/// stored as equal-weight data.
final class CravingActionServiceTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeService(_ store: CravingStore = InMemoryCravingStore()) -> CravingActionService {
        let clockDate = now
        return CravingActionService(cravingStore: store, clock: { clockDate })
    }

    // MARK: startDelay

    func testStartDelayCreatesACravingThatIsAlsoADelay() throws {
        let store = InMemoryCravingStore()
        let service = makeService(store)

        let craving = try service.startDelay(minutes: 10)

        XCTAssertEqual(craving.delayMinutes, 10)
        XCTAssertEqual(craving.startedAt, now, "the delay starts now")
        XCTAssertEqual(craving.timestamp, now)
        XCTAssertNil(craving.outcome, "a fresh craving has no outcome yet")
        XCTAssertEqual(try store.all().count, 1)
    }

    func testStartDelayRecordsLastUsedWhenTheMinutesMatchAPreset() throws {
        let store = InMemoryCravingStore()
        let service = makeService(store)

        _ = try service.startDelay(minutes: DelayDuration.fifteen.minutes)

        XCTAssertEqual(try store.lastUsedDuration(), .fifteen, "a preset duration is remembered as last-used (rule 7)")
    }

    func testStartDelayWithNonPresetMinutesLeavesLastUsedUnset() throws {
        let store = InMemoryCravingStore()
        let service = makeService(store)

        _ = try service.startDelay(minutes: 7) // not a DelayDuration preset

        XCTAssertNil(try store.lastUsedDuration(), "a non-preset duration is not stored as a preset last-used")
    }

    // MARK: record — idempotent by id (contract §5)

    func testRecordSetsOutcomeAndStampsEndedAt() throws {
        let store = InMemoryCravingStore()
        let service = makeService(store)
        let craving = try service.startDelay(minutes: 5)

        try service.record(craving.id, outcome: .resisted)

        let updated = try XCTUnwrap(try store.all().first { $0.id == craving.id })
        XCTAssertEqual(updated.outcome, .resisted)
        XCTAssertEqual(updated.endedAt, now, "endedAt is stamped when the outcome is first recorded")
    }

    func testRecordTwiceKeepsTheFirstOutcome() throws {
        let store = InMemoryCravingStore()
        let service = makeService(store)
        let craving = try service.startDelay(minutes: 5)

        try service.record(craving.id, outcome: .resisted)
        try service.record(craving.id, outcome: .gaveIn) // must be a no-op

        let updated = try XCTUnwrap(try store.all().first { $0.id == craving.id })
        XCTAssertEqual(updated.outcome, .resisted, "the first recorded outcome stands; the second is ignored (§5)")
    }

    func testRecordGaveInIsStoredAsEqualWeightData() throws {
        let store = InMemoryCravingStore()
        let service = makeService(store)
        let craving = try service.startDelay(minutes: 5)

        try service.record(craving.id, outcome: .gaveIn)

        XCTAssertEqual(try store.all().first?.outcome, .gaveIn,
                       "gaveIn is recorded plainly — never dropped or flagged as failure")
    }

    func testRecordUnknownIdThrows() throws {
        let service = makeService()

        let unknown = UUID()
        XCTAssertThrowsError(try service.record(unknown, outcome: .resisted)) { error in
            guard case CravingActionError.cravingNotFound(let id) = error else {
                return XCTFail("expected cravingNotFound, got \(error)")
            }
            XCTAssertEqual(id, unknown)
        }
    }
}
