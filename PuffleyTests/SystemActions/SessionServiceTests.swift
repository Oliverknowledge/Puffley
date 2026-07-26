import XCTest
@testable import Puffley

/// The load-bearing session-counting tests (contract §1, §5). A session never
/// contributes a separate count: its puffs ARE ordinary `PuffEntry` records
/// stamped with the session id, so Progress/Today count them exactly once.
/// Ending with an estimated total writes at most ONE estimated delta entry and
/// never drops the total below what's already logged. `start`/`end` are safe
/// against repeat invocation (never a second active session; idempotent end).
final class SessionServiceTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func services(now: Date? = nil)
        -> (puff: InMemoryPuffStore, session: InMemoryVapeSessionStore,
            logging: PuffLoggingService, service: SessionService) {
        let clockDate = now ?? self.now
        let puff = InMemoryPuffStore()
        let session = InMemoryVapeSessionStore()
        let clock: @Sendable () -> Date = { clockDate }
        return (puff, session,
                PuffLoggingService(puffStore: puff, sessionStore: session, clock: clock),
                SessionService(sessionStore: session, puffStore: puff, clock: clock))
    }

    // MARK: start

    func testStartOpensExactlyOneActiveSession() throws {
        let (_, sessionStore, _, service) = services()

        let started = try service.start(source: .intent)

        XCTAssertNil(started.endedAt, "a freshly started session is active")
        XCTAssertEqual(started.source, .intent)
        XCTAssertEqual(try sessionStore.all().count, 1)
        XCTAssertEqual(try sessionStore.activeSession()?.id, started.id)
    }

    func testStartWhileActiveReturnsTheExistingSessionAndNeverOpensASecond() throws {
        let (_, sessionStore, _, service) = services()

        let first = try service.start(source: .app)
        let second = try service.start(source: .intent)

        XCTAssertEqual(first.id, second.id, "starting while one is open returns the existing session (§5)")
        XCTAssertEqual(second.source, .app, "the original session is unchanged — not re-sourced")
        XCTAssertEqual(try sessionStore.all().count, 1, "there is never a second active session")
    }

    // MARK: no double-count — session puffs ARE the day's puffs

    func testSessionPuffsAreTheSameRecordsCountedOnceForBothDayAndSession() throws {
        let (puffStore, _, logging, service) = services()

        let session = try service.start(source: .app)
        _ = try logging.logSingle()
        _ = try logging.logSingle()
        _ = try logging.logBatch() // +5 estimate

        let dayCount = try puffStore.entries(onDayOf: now, calendar: .current).reduce(0) { $0 + $1.count }
        let sessionCount = try service.loggedPuffCount(inSession: session.id)

        XCTAssertEqual(dayCount, 7, "1 + 1 + 5")
        XCTAssertEqual(sessionCount, 7, "the session total is the SAME records — no separate aggregate")
        XCTAssertEqual(dayCount, sessionCount, "no double-counting: session puffs are the day's puffs")
        XCTAssertEqual(try puffStore.allEntries().count, 3, "three physical records back both totals")
    }

    func testStandalonePuffsAreNotAttributedToASession() throws {
        let (_, _, logging, service) = services()

        _ = try logging.logSingle() // before any session -> standalone
        let session = try service.start(source: .app)
        _ = try logging.logSingle() // during session

        XCTAssertEqual(try service.loggedPuffCount(inSession: session.id), 1,
                       "only puffs logged while the session was open belong to it")
    }

    // MARK: end — estimated delta

    func testEndWithHigherEstimateWritesExactlyOneEstimatedDeltaEntry() throws {
        let (puffStore, _, logging, service) = services()

        let session = try service.start(source: .app)
        _ = try logging.logSingle()
        _ = try logging.logSingle() // logged = 2

        let ended = try service.end(estimatedTotal: 5)

        let sessionEntries = try puffStore.entries(inSession: session.id)
        XCTAssertEqual(sessionEntries.count, 3, "two logged + one delta entry")
        let delta = try XCTUnwrap(sessionEntries.first { $0.isEstimate })
        XCTAssertEqual(delta.count, 3, "delta = estimatedTotal(5) - logged(2)")
        XCTAssertEqual(delta.timestamp, ended.endedAt, "the delta lands at endedAt")
        XCTAssertEqual(try service.loggedPuffCount(inSession: session.id), 5, "session total now equals the estimate")
        XCTAssertTrue(ended.isEstimated, "provenance flag set once an estimate is confirmed")
    }

    func testEndWithEqualTotalWritesNoExtraEntry() throws {
        let (puffStore, _, logging, service) = services()

        let session = try service.start(source: .app)
        _ = try logging.logSingle()
        _ = try logging.logSingle() // logged = 2

        let ended = try service.end(estimatedTotal: 2)

        XCTAssertEqual(try puffStore.entries(inSession: session.id).count, 2, "equal total writes nothing extra")
        XCTAssertFalse(ended.isEstimated, "no estimate delta -> provenance stays exact")
    }

    func testEndWithNilTotalWritesNoExtraEntry() throws {
        let (puffStore, _, logging, service) = services()

        let session = try service.start(source: .app)
        _ = try logging.logSingle()

        _ = try service.end(estimatedTotal: nil)

        XCTAssertEqual(try puffStore.entries(inSession: session.id).count, 1)
    }

    func testEndCanNeverDriveTheTotalBelowWhatIsLogged() throws {
        let (puffStore, _, logging, service) = services()

        let session = try service.start(source: .app)
        _ = try logging.logBatch()   // logged = 5
        _ = try logging.logSingle()  // logged = 6

        let ended = try service.end(estimatedTotal: 2) // below logged

        XCTAssertEqual(try puffStore.entries(inSession: session.id).count, 2, "no negative delta is ever written")
        XCTAssertEqual(try service.loggedPuffCount(inSession: session.id), 6, "total floored at what's logged")
        XCTAssertFalse(ended.isEstimated)
    }

    // MARK: end — idempotency (contract §5)

    func testEndTwiceIsANoOpAfterTheFirst() throws {
        let (puffStore, _, logging, service) = services()

        let session = try service.start(source: .app)
        _ = try logging.logSingle() // logged = 1

        let firstEnd = try service.end(estimatedTotal: 4) // writes delta of 3
        let entryCountAfterFirst = try puffStore.allEntries().count

        let secondEnd = try service.end(estimatedTotal: 10) // must be a no-op

        XCTAssertEqual(secondEnd.id, firstEnd.id, "ending again returns the already-ended session")
        XCTAssertEqual(try puffStore.allEntries().count, entryCountAfterFirst,
                       "a second end writes no further delta — idempotent")
        XCTAssertEqual(try service.loggedPuffCount(inSession: session.id), 4, "total unchanged by the repeat end")
    }

    func testEndWithNoSessionEverStartedThrows() throws {
        let (_, _, _, service) = services()

        XCTAssertThrowsError(try service.end(estimatedTotal: nil)) { error in
            guard case SessionServiceError.noSessionToEnd = error else {
                return XCTFail("expected noSessionToEnd, got \(error)")
            }
        }
    }

    func testAfterEndingStartOpensAFreshDistinctSession() throws {
        let (_, _, _, service) = services()

        let first = try service.start(source: .app)
        _ = try service.end(estimatedTotal: nil)
        let second = try service.start(source: .intent)

        XCTAssertNotEqual(first.id, second.id, "a new start after an end is a genuinely new session")
        XCTAssertNil(second.endedAt)
    }
}
